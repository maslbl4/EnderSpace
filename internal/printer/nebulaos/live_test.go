package nebulaos

// Живая проверка драйвера против реального принтера (по умолчанию
// 192.168.3.110, переопределяется ENDERSPACE_LIVE_NEBULAOS_IP). Запускается
// только с ENDERSPACE_LIVE=1, в обычном прогоне пропускается:
//
//	$env:ENDERSPACE_LIVE=1; go test ./internal/printer/nebulaos/ -run TestLive -v -count=1

import (
	"context"
	"os"
	"testing"
	"time"
)

// Info + ListFiles против живого принтера. Пустой список файлов — штатно
// (печатать не обязательно); пустая версия NebulaOS — нет: значит
// /machine/nebulaos/info или /server/info не распознаны.
func TestLiveClient(t *testing.T) {
	if os.Getenv("ENDERSPACE_LIVE") != "1" {
		t.Skip("live-тест: задайте ENDERSPACE_LIVE=1")
	}
	ip := os.Getenv("ENDERSPACE_LIVE_NEBULAOS_IP")
	if ip == "" {
		ip = "192.168.3.110"
	}
	c := New(ip)
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	info, err := c.Info(ctx)
	if err != nil {
		t.Fatalf("Info: %v", err)
	}
	t.Logf("Info: model=%s firmware=%s", info.Model, c.firmware)
	if c.firmware == "" {
		t.Error("версия NebulaOS пустая")
	}

	files, err := c.ListFiles(ctx)
	if err != nil {
		t.Fatalf("ListFiles: %v", err)
	}
	t.Logf("ListFiles: %d файлов", len(files))

	ms, ok, err := c.MeasureStorage(ctx)
	if err != nil {
		t.Fatalf("MeasureStorage: %v", err)
	}
	t.Logf("MeasureStorage: ok=%v free=%d total=%d", ok, ms.FreeBytes, ms.TotalBytes)
	if ok && (ms.FreeBytes < 0 || ms.FreeBytes > ms.TotalBytes) {
		t.Errorf("метрики не вменяемые: %+v", ms)
	}
}
