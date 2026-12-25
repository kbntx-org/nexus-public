package node

import (
	"context"
	"os"
	"path/filepath"
	"testing"
)

func TestFindDisk(t *testing.T) {
	sysPath := t.TempDir()
	for disk, page := range map[string]string{
		"sda": "\x00\x80\x00\x0aincus_root",
		"sdb": "\x00\x80\x00\x0dincus_csi1234",
		"sdc": "",
	} {
		directory := filepath.Join(sysPath, "block", disk, "device")
		if err := os.MkdirAll(directory, directoryMode); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(directory, "vpd_pg80"), []byte(page), fileMode); err != nil {
			t.Fatal(err)
		}
	}
	disks := NewSystemDisks(sysPath, "/dev")

	device, err := disks.Find(t.Context(), "incus_csi1234")
	if err != nil || device != "/dev/sdb" {
		t.Errorf("found %q (%v), expected /dev/sdb", device, err)
	}

	cancelled, cancel := context.WithCancel(t.Context())
	cancel()
	for _, serial := range []string{"incus_csi", ""} {
		if device, err := disks.Find(cancelled, serial); err == nil {
			t.Errorf("serial %q matched %q", serial, device)
		}
	}
}

func TestDiskSize(t *testing.T) {
	const sizeBytes = 4096
	device := filepath.Join(t.TempDir(), "disk")
	if err := os.WriteFile(device, make([]byte, sizeBytes), fileMode); err != nil {
		t.Fatal(err)
	}
	size, err := NewSystemDisks("/sys", "/dev").Size(device)
	if err != nil || size != sizeBytes {
		t.Errorf("size is %d (%v), expected %d", size, err, sizeBytes)
	}
}
