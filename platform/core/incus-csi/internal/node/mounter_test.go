package node

import "testing"

func TestUsage(t *testing.T) {
	usage, err := NewSystemMounter().Usage(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	if usage.TotalBytes <= 0 || usage.UsedBytes+usage.AvailableBytes > usage.TotalBytes {
		t.Errorf("inconsistent usage: %+v", usage)
	}
}
