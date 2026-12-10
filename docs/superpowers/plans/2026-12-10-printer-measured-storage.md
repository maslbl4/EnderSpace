# Measured Printer Storage Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Карточка «Внутренняя память» показывает реальные «Свободно/Система» с NebulaOS-принтера (эндпоинт отдаёт df), для стоковой прошивки — прежние оценки.

**Architecture:** Новый метод `MeasureStorage` в общем интерфейсе `printer.Printer`: NebulaOS-драйвер читает `/machine/nebulaos/info`, остальные реализации возвращают `ok=false`; `App.Storage()` при `ok=true` собирает Storage из измеренных значений, иначе — прежняя формула; UI убирает «≈» по флагу `Storage.Measured`.

**Tech Stack:** Go (Wails v3), React/TS, httptest-моки, live-тесты с `ENDERSPACE_LIVE=1`.

**Spec:** `docs/superpowers/specs/2026-12-10-printer-measured-storage-design.md`

## Global Constraints

- PowerShell 7; перед go/wails-командами: `$env:TMP=$env:TEMP="C:\Users\60230352\go-cache"` (обход AV при линковке).
- `go build ./...` сломан шаблоном `build/ios` — собирать `go build .`; проверки: `gofmt -l internal/ main.go`, `go vet ./internal/...`, `go test ./internal/... -count=1`.
- Коммиты — Conventional Commits, описание на английском (см. `git log`).
- Комментарии/доки в Go и фронтенде — на русском, в стиле соседнего кода.
- Живой принтер: 192.168.3.110 (NebulaOS 1.0.5), live-тесты только с `ENDERSPACE_LIVE=1`.
- Без новых зависимостей (Go и npm).

## Review Focus

- `/machine/nebulaos/info` ошибается (сеть/404), а ListFiles работает → фолбэк на оценки, без ошибки в UI. → Task 3, тест `TestStorageMeasuredFallback` (случай measureErr).
- Старый NebulaOS без поля `storage` в ответе → `TotalBytes=0` → фолбэк на оценки. → Task 3, тот же тест (случай zeroTotal).
- Стоковая Creality (`ok=false`) → оценки как раньше, `Measured=false`. → Task 3, существующий `TestStorageSumsSizes` (+assert `Measured=false`).
- Диск заполнен: `free_bytes=0` → measured-путь, Free=0, карточка не падает (деление на `total` защищено в компоненте). → Task 3, тест `TestStorageMeasuredZeroFree`.
- `config.totalBytes` задан меньше измеренного free → фолбэк (не «свободно больше всего»). → Task 3, тот же тест (случай freeExceedsTotal).

---

### Task 1: Метод MeasureStorage в интерфейсе + заглушки во всех реализациях

**Files:**
- Modify: `internal/printer/printer.go` (тип `MeasuredStorage`, метод в интерфейсе)
- Modify: `internal/printer/creality/client.go` (no-op)
- Modify: `internal/printer/nebulaos/client.go` (no-op, реальная логика — Task 2)
- Modify: `internal/printer/emulator/emulator.go` (no-op)
- Modify: `internal/app/detect.go` (делегирование в `detectingPrinter`)
- Test: `internal/app/app_test.go` (stub'ы `mockPrinter`, `countingDownloader`)

**Interfaces:**
- Produces: `printer.MeasuredStorage{FreeBytes, TotalBytes int64}`; `MeasureStorage(ctx context.Context) (printer.MeasuredStorage, bool, error)` — все реализации `printer.Printer` обязаны его иметь. Пустой/`ok=false` результат = «ОС не сообщает метрики».

- [ ] **Step 1: Добавить тип и метод в интерфейс**

В `internal/printer/printer.go`: после блока `ErrNotFound`/`Info` добавить тип:

```go
// MeasuredStorage — реальные метрики диска, которые сообщает ОС принтера
// (NebulaOS: storage.free_bytes / storage.total_bytes из
// /machine/nebulaos/info): свободное место и размер раздела данных.
type MeasuredStorage struct {
	FreeBytes  int64
	TotalBytes int64
}
```

В интерфейс `Printer` (после `WatchStatus`) — метод с комментарием:

```go
	// MeasureStorage — реальные метрики диска, если ОС принтера их
	// сообщает (NebulaOS). ok=false — не сообщает (стоковая прошивка,
	// эмулятор): слой приложения использует оценки.
	MeasureStorage(ctx context.Context) (MeasuredStorage, bool, error)
```

- [ ] **Step 2: Убедиться, что без реализаций не компилируется**

Run: `go vet ./internal/...`
Expected: FAIL — «does not implement printer.Printer» у `*creality.Client`, `*nebulaos.Client`, `*emulator.Emulator`, `*detectingPrinter`, `*mockPrinter`, `*countingDownloader`.

- [ ] **Step 3: Реализовать заглушки**

`internal/printer/creality/client.go` (no-op, комментарий: стоковая прошивка df не отдаёт — оценки считает слой приложения). `internal/printer/nebulaos/client.go` — пока аналогичный no-op (заменит Task 2). `internal/printer/emulator/emulator.go` — no-op (in-memory памяти нет). Все три:

```go
func (c *Client) MeasureStorage(ctx context.Context) (printer.MeasuredStorage, bool, error) {
	return printer.MeasuredStorage{}, false, nil
}
```

(у emulator ресивер `e *Emulator`).

`internal/app/detect.go` — как все остальные методы `detectingPrinter` (после `WatchStatus`):

```go
func (d *detectingPrinter) MeasureStorage(ctx context.Context) (printer.MeasuredStorage, bool, error) {
	c, err := d.driver()
	if err != nil {
		return printer.MeasuredStorage{}, false, err
	}
	return c.MeasureStorage(ctx)
}
```

`internal/app/app_test.go` — у `mockPrinter` поля (в конец structs) и метод:

```go
	measured   printer.MeasuredStorage
	measuredOK bool
	measureErr error
```

```go
func (m *mockPrinter) MeasureStorage(ctx context.Context) (printer.MeasuredStorage, bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.measureErr != nil {
		return printer.MeasuredStorage{}, false, m.measureErr
	}
	return m.measured, m.measuredOK, nil
}
```

У `countingDownloader` — делегирование, как у всех остальных методов:

```go
func (c *countingDownloader) MeasureStorage(ctx context.Context) (printer.MeasuredStorage, bool, error) {
	return c.m.MeasureStorage(ctx)
}
```

- [ ] **Step 4: Проверить сборку и тесты**

Run: `gofmt -l internal/ main.go` → пусто; `go vet ./internal/...` → ok; `go test ./internal/... -count=1` → все PASS.

- [ ] **Step 5: Commit**

```bash
git add internal/printer/printer.go internal/printer/creality/client.go internal/printer/nebulaos/client.go internal/printer/emulator/emulator.go internal/app/detect.go internal/app/app_test.go
git commit -m "feat(printer): add MeasureStorage to printer interface with no-op drivers"
```

---

### Task 2: NebulaOS — реальные метрики из /machine/nebulaos/info

**Files:**
- Modify: `internal/printer/nebulaos/client.go` (заменить no-op)
- Modify: `internal/printer/nebulaos/client_test.go` (фикстура + тесты)
- Modify: `internal/printer/nebulaos/live_test.go` (логировать метрики)

**Interfaces:**
- Consumes: `getJSON(ctx, path, out)` (умееет снимать обёртку `{"result":...}`); mock `testMoonraker.json(w, raw)` (обёртка по умолчанию, `mk.wrap=false` — legacy).
- Produces: `MeasureStorage` у `*nebulaos.Client` возвращает `ok=true` с реальными байтами, когда эндпоинт отвечает; `ok=false`+error — при ошибке HTTP.

- [ ] **Step 1: Обновить mock-фикстуру и написать failing-тест**

В `client_test.go`, фикстура `/machine/nebulaos/info` (реальные значения с принтера):

```go
mk.json(w, `{"build":{"available":true,"nebulaos_version":"1.0.2","build_date":"2026-11-09"},"slot":"a","storage":{"free_bytes":4876820480,"total_bytes":6296469504}}`)
```

Новый тест:

```go
func TestMeasureStorage(t *testing.T) {
	mk := newTestMoonraker(t)
	c := mk.client()
	ms, ok, err := c.MeasureStorage(context.Background())
	if err != nil {
		t.Fatalf("MeasureStorage: %v", err)
	}
	if !ok {
		t.Fatal("ok = false, want true")
	}
	if ms.FreeBytes != 4876820480 || ms.TotalBytes != 6296469504 {
		t.Errorf("ms = %+v, want free=4876820480 total=6296469504", ms)
	}
}
```

В существующий `TestLegacyRawFormat` (конец функции) добавить проверку, что metric читаются и в legacy-формате:

```go
	if ms, ok, err := c.MeasureStorage(context.Background()); err != nil || !ok ||
		ms.FreeBytes != 4876820480 {
		t.Errorf("MeasureStorage legacy: ok=%v ms=%+v err=%v", ok, ms, err)
	}
```

- [ ] **Step 2: Прогнать — должно упасть**

Run: `go test ./internal/printer/nebulaos/ -run 'TestMeasureStorage|TestLegacyRawFormat' -v -count=1`
Expected: FAIL — `ok=false` (no-op из Task 1).

- [ ] **Step 3: Реализовать в драйвере**

В `client.go` заменить no-op:

```go
// MeasureStorage — реальные метрики диска: /machine/nebulaos/info →
// storage.free_bytes / storage.total_bytes (раздел данных /usr/data).
func (c *Client) MeasureStorage(ctx context.Context) (printer.MeasuredStorage, bool, error) {
	var ni struct {
		Storage struct {
			FreeBytes  int64 `json:"free_bytes"`
			TotalBytes int64 `json:"total_bytes"`
		} `json:"storage"`
	}
	if err := c.getJSON(ctx, "/machine/nebulaos/info", &ni); err != nil {
		return printer.MeasuredStorage{}, false, err
	}
	return printer.MeasuredStorage{
		FreeBytes:  ni.Storage.FreeBytes,
		TotalBytes: ni.Storage.TotalBytes,
	}, true, nil
}
```

- [ ] **Step 4: Live-тест логирует метрики**

В `live_test.go` после блока ListFiles добавить:

```go
	ms, ok, err := c.MeasureStorage(ctx)
	if err != nil {
		t.Fatalf("MeasureStorage: %v", err)
	}
	t.Logf("MeasureStorage: ok=%v free=%d total=%d", ok, ms.FreeBytes, ms.TotalBytes)
	if ok && (ms.FreeBytes < 0 || ms.FreeBytes > ms.TotalBytes) {
		t.Errorf("метрики не вменяемые: %+v", ms)
	}
```

- [ ] **Step 5: Прогнать**

Run: `go test ./internal/printer/nebulaos/ -count=1` → PASS (live-тест без `ENDERSPACE_LIVE` skip'нется).

- [ ] **Step 6: Commit**

```bash
git add internal/printer/nebulaos/client.go internal/printer/nebulaos/client_test.go internal/printer/nebulaos/live_test.go
git commit -m "feat(nebulaos): report measured disk stats from /machine/nebulaos/info"
```

---

### Task 3: Слой приложения — Storage из измеренных значений

**Files:**
- Modify: `internal/printer/printer.go` (поле `Storage.Measured`)
- Modify: `internal/app/app.go` (`Storage()`)
- Test: `internal/app/app_test.go`

**Interfaces:**
- Consumes: `MeasureStorage` (Task 1/2), `cfg.Total()` (8 GiB по умолчанию), `cfg.System()` (512 MiB).
- Produces: `printer.Storage{Total, Used, System, Free int64; Measured bool}`; `App.Storage() (printer.Storage, error)` — при измерении: `Free=FreeBytes`, `System=Total−Free−Used` (кламп ≥ 0), `Measured=true`; иначе — прежняя формула, `Measured=false`.

- [ ] **Step 1: Поле Measured + failing-тесты**

В `printer.go` у `Storage` добавить поле (обновить комментарий структуры):

```go
	// Measured — Free и System от принтера, а не оценки: UI убирает «≈».
	Measured bool
```

В `app_test.go` — три новых теста рядом с `TestStorageSumsSizes` (константы: `config.DefaultTotalBytes` = 8 GiB, `config.DefaultSystemBytes` = 512 MiB):

```go
func TestStorageMeasured(t *testing.T) {
	m := &mockPrinter{
		files:      []printer.File{{Path: "/p", Name: "a.gcode", Size: 100}},
		measured:   printer.MeasuredStorage{FreeBytes: 4876820480, TotalBytes: 6296469504},
		measuredOK: true,
	}
	app := newTestApp(t, m)
	app.connected = true
	app.client = m

	st, err := app.Storage()
	if err != nil {
		t.Fatalf("Storage: %v", err)
	}
	if !st.Measured {
		t.Error("Measured = false, want true")
	}
	if st.Free != 4876820480 || st.Used != 100 {
		t.Errorf("Free/Used = %d/%d, want 4876820480/100", st.Free, st.Used)
	}
	wantSystem := config.DefaultTotalBytes - 4876820480 - 100
	if st.System != wantSystem {
		t.Errorf("System = %d, want Total-Free-Used = %d", st.System, wantSystem)
	}
}
```

```go
func TestStorageMeasuredZeroFree(t *testing.T) {
	m := &mockPrinter{
		files:      []printer.File{{Path: "/p", Name: "a.gcode", Size: 100}},
		measured:   printer.MeasuredStorage{FreeBytes: 0, TotalBytes: 6296469504},
		measuredOK: true,
	}
	app := newTestApp(t, m)
	app.connected = true
	app.client = m

	st, err := app.Storage()
	if err != nil {
		t.Fatalf("Storage: %v", err)
	}
	if !st.Measured || st.Free != 0 {
		t.Errorf("Measured/Free = %v/%d, want true/0 (диск полон)", st.Measured, st.Free)
	}
}
```

```go
func TestStorageMeasuredFallback(t *testing.T) {
	mkCase := func(set func(m *mockPrinter)) (printer.Storage, error) {
		m := &mockPrinter{
			files:      []printer.File{{Path: "/p", Name: "a.gcode", Size: 300}},
			measured:   printer.MeasuredStorage{FreeBytes: 4876820480, TotalBytes: 6296469504},
			measuredOK: true,
		}
		set(m)
		app := newTestApp(t, m)
		app.connected = true
		app.client = m
		return app.Storage()
	}
	wantEstimate := func(name string, st printer.Storage, err error) {
		t.Helper()
		if err != nil {
			t.Fatalf("%s: Storage: %v", name, err)
		}
		if st.Measured {
			t.Errorf("%s: Measured = true, want false (оценки)", name)
		}
		if st.Free != config.DefaultTotalBytes-300-config.DefaultSystemBytes {
			t.Errorf("%s: Free = %d, want оценка Total-Used-System", name, st.Free)
		}
	}
	// Эндпоинт недоступен (сеть/404) — оценки, без ошибки.
	st, err := mkCase(func(m *mockPrinter) { m.measureErr = errors.New("mock: down") })
	wantEstimate("error", st, err)
	// Старый NebulaOS без поля storage — TotalBytes=0.
	st, err = mkCase(func(m *mockPrinter) { m.measured = printer.MeasuredStorage{} })
	wantEstimate("zeroTotal", st, err)
	// Конфиг totalBytes меньше измеренного free.
	st, err = mkCase(func(m *mockPrinter) {
		m.measured = printer.MeasuredStorage{FreeBytes: 9000000000, TotalBytes: 6296469504}
	})
	wantEstimate("freeExceedsTotal", st, err)
	// Отрицательное free (битые/чужие метрики) — тоже фолбэк, не минус в UI.
	st, err = mkCase(func(m *mockPrinter) {
		m.measured = printer.MeasuredStorage{FreeBytes: -5, TotalBytes: 6296469504}
	})
	wantEstimate("negativeFree", st, err)
}
```

В существующий `TestStorageSumsSizes` добавить в конец:

```go
	if st.Measured {
		t.Error("Measured = true, want false (mock не измеряет)")
	}
```

- [ ] **Step 2: Прогнать — должно упасть**

Run: `go test ./internal/app/ -run 'TestStorage' -v -count=1`
Expected: FAIL — `Measured=false` / Free по старой формуле.

- [ ] **Step 3: Реализовать в App.Storage()**

В `internal/app/app.go` заменить тело `Storage()` (комментарий функции обновить: измеренные значения — при `ok`; иначе оценки):

```go
	total := a.cfg.Total()
	if ms, measured, err := client.MeasureStorage(context.Background()); err == nil &&
		measured && ms.TotalBytes > 0 && ms.FreeBytes >= 0 && ms.FreeBytes <= total {
		system := total - ms.FreeBytes - used
		if system < 0 {
			system = 0
		}
		return printer.Storage{Total: total, Used: used, System: system, Free: ms.FreeBytes, Measured: true}, nil
	}
	system := a.cfg.System()
	free := total - used - system
	if free < 0 {
		free = 0
	}
	return printer.Storage{Total: total, Used: used, System: system, Free: free}, nil
```

(всё после подсчёта `used`, как в текущей функции).

- [ ] **Step 4: Прогнать**

Run: `gofmt -l internal/ main.go` (пусто), `go vet ./internal/...`, `go test ./internal/... -count=1` → PASS.

- [ ] **Step 5: Commit**

```bash
git add internal/printer/printer.go internal/app/app.go internal/app/app_test.go
git commit -m "feat(app): use measured printer storage when driver reports it"
```

---

### Task 4: Фронтенд — «≈» только для оценок + итоговая сборка

**Files:**
- Modify: `frontend/src/components/StorageCard.tsx`
- Regenerate: `frontend/bindings/ender-space/internal/printer/models.ts` (поле `Measured`)
- (bindings — артефакт, не коммитить руками: сгенерировать и коммитить вместе с кодом)

**Interfaces:**
- Consumes: `Storage.Measured: boolean` (bindings), существующий `formatBytes`.
- Produces: карточка без «≈» при `Measured=true` (строка «Свободно», легенда «Система», оба тултипа).

- [ ] **Step 1: Регенерировать bindings**

Run (из корня репо): `wails3 generate bindings -clean=true -ts -i`
Expected: `frontend/bindings/.../models.ts` содержит `Measured: boolean` у `Storage` (проверить: `git diff frontend/bindings`).

- [ ] **Step 2: StorageCard — условное «≈»**

В `StorageCard.tsx`: после `const total = ...` добавить:

```tsx
  // «≈» — только для оценок; Measured — значения от принтера.
  const approx = storage.Measured ? '' : '≈ ';
```

Заменить жёсткие «≈»:
- тултип (легенда System): `value: \`${approx}${formatBytes(storage.System)}\``
- тултип (свободно): `value: \`${approx}${formatBytes(storage.Free)}\``
- легенда: `{t('storageSystem')} {approx}{formatBytes(storage.System)}`
- строка памяти: `{t('storageFree')} {approx}{formatBytes(storage.Free)} · …`

Обновить комментарий-шапку файла (строки про «всегда оценки») под новый смысл.

- [ ] **Step 3: Собрать фронтенд (проверка типов)**

Run: `cd frontend; npm run build`
Expected: tsc + vite без ошибок.

- [ ] **Step 4: Полный прогон Go + живой тест**

Run: `gofmt -l internal/ main.go` (пусто); `go vet ./internal/...`; `go test ./internal/... -count=1` → PASS.
Run: `$env:ENDERSPACE_LIVE="1"; go test ./internal/printer/nebulaos/ -run TestLiveClient -v -count=1`
Expected: PASS; в логах `MeasureStorage: ok=true free≈4.8e9 total≈6.3e9`.

- [ ] **Step 5: Продакшен-сборка**

Run: `wails3 build` (с `$env:TMP=$env:TEMP=...`)
Expected: свежий `bin/ender-space.exe`.

- [ ] **Step 6: Commit**

```bash
git add frontend/src/components/StorageCard.tsx frontend/bindings
git commit -m "feat(ui): drop approximation marks when storage is measured by the printer"
```
