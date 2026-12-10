# Реальная статистика памяти принтера (NebulaOS) — дизайн

**Дата:** 2026-12-10 · **Статус:** одобрен пользователем

## Intent

Карточка «Внутренняя память» сейчас — чистая оценка: «Свободно ≈» = eMMC 8 ГБ −
G-коды пользователя − 512 МБ (константа «система»), т.к. стоковая прошивка
не отдаёт df. NebulaOS реальную статистику **отдаёт**:
`GET /machine/nebulaos/info` → `storage.free_bytes` / `storage.total_bytes`
(раздел данных `/usr/data`). Цель: для NebulaOS показывать измеренные значения
(«≈» исчезает), для стоковой прошивки — ничего не менять (оценки).

## Goals / non-goals

- Goal: Free (и выведенный System) берутся с принтера, когда ОС их сообщает;
  «Свободно» совпадает с экраном самого принтера.
- Goal: креалити-драйвер, эмулятор и оценка как фолбэк при недоступности
  эндпоинта — без изменений в поведении.
- Non-goal: новые точки обновления в UI (обновляется там же: подключение, ⟳,
  после удаления), новые i18n-строки, вывод read_only/boot_check.

## Подход (выбран)

Метод `MeasureStorage` в общем интерфейсе `printer.Printer`:

```go
// MeasuredStorage — реальные метрики диска, которые сообщает ОС принтера
// (NebulaOS: storage.free_bytes / storage.total_bytes).
type MeasuredStorage struct {
    FreeBytes  int64 // свободно на разделе данных
    TotalBytes int64 // размер раздела данных
}

// в printer.Printer:
MeasureStorage(ctx context.Context) (MeasuredStorage, bool, error) // ok=false — ОС не сообщает
```

- `nebulaos`: `GET /machine/nebulaos/info` → `storage.free_bytes/total_bytes`, `ok=true`.
- `creality` / `emulator`: `ok=false` (эндпоинта нет) — слой приложения считает
  оценки как сейчас.
- `detectingPrinter`: делегирует активному драйверу.
- Слой приложения (`App.Storage`): при `ok` и вменяемых значениях
  (`TotalBytes > 0`, `FreeBytes <= Total`) — `Free = FreeBytes`,
  `Used = сумма G-кодов` (как сейчас), `Total = eMMC` (конфиг, 8 GiB),
  `System = Total − Free − Used` (выведенный остаток: ОС + данные Moonraker,
  кламп ≥ 0), `Measured = true`. Иначе — прежняя формула, `Measured = false`.
- UI (`StorageCard`): новое поле `Storage.Measured`; при `true` символ «≈»
  убирается у «Свободно» и «Системы» (легенда + тултип + строка «Свободно»).
  Строка «Всего … (eMMC)» не меняется.

## Отказанные варианты

- **Total = 6,3 ГБ (раздел)** вместо eMMC 8 ГБ: метка «(eMMC)» в карточке
  перестала бы соответствовать, «Свободно» расхождение с eMMC-сегментами.
  Отклонено (подтверждено пользователем).
- Опциональный интерфейс (`type assert`): ломается на `detectingPrinter`
  (ассерция на обёртку не видит драйвер под ней) — против стиля проекта,
  где все методы делегируются явно.

## Тесты

- Драйвер: mock NebulaOS с `storage` в фикстуре `/machine/nebulaos/info`
  (реальные значения с принтера: free 4876820480 / total 6296469504);
  оба формата ответов (обёртка `{"result":...}` и legacy); live-тест
  логирует measured-метрики.
- App: measured-путь, free=0, фолбэки (ошибка эндпоинта, `TotalBytes=0`,
  `FreeBytes > Total`), креалити-оценка не меняется (`Measured=false`).
- Фронтенд: `npm run build` (tsc) после регенерации bindings.
