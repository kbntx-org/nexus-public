package controller

import (
	"context"
	"testing"

	"github.com/container-storage-interface/spec/lib/go/csi"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/incus"
)

const testNode = "worker"

// Any call that would change the volume panics.
type fakeStore struct {
	volumeStore
	volume incus.Volume
}

func (f fakeStore) GetVolume(context.Context, string) (incus.Volume, error) {
	return f.volume, nil
}

func TestVolumesInUseAreProtected(t *testing.T) {
	service := NewService(fakeStore{volume: incus.Volume{Name: "data", Instances: []string{"other"}}})

	_, err := service.DeleteVolume(t.Context(), &csi.DeleteVolumeRequest{VolumeId: "data"})
	if status.Code(err) != codes.FailedPrecondition {
		t.Errorf("deleting an attached volume returned %v", err)
	}
	_, err = service.ControllerPublishVolume(t.Context(), &csi.ControllerPublishVolumeRequest{
		VolumeId:         "data",
		NodeId:           testNode,
		VolumeCapability: capability(csi.VolumeCapability_AccessMode_SINGLE_NODE_SINGLE_WRITER),
	})
	if status.Code(err) != codes.FailedPrecondition {
		t.Errorf("attaching to a second node returned %v", err)
	}
}

func TestBlockVolumeRequiresSinglePod(t *testing.T) {
	_, err := NewService(fakeStore{}).CreateVolume(t.Context(), &csi.CreateVolumeRequest{
		Name:               "data",
		VolumeCapabilities: []*csi.VolumeCapability{capability(csi.VolumeCapability_AccessMode_SINGLE_NODE_MULTI_WRITER)},
	})
	if status.Code(err) != codes.InvalidArgument {
		t.Errorf("creating a shared block volume returned %v", err)
	}
}

func capability(mode csi.VolumeCapability_AccessMode_Mode) *csi.VolumeCapability {
	return &csi.VolumeCapability{
		AccessType: &csi.VolumeCapability_Block{Block: &csi.VolumeCapability_BlockVolume{}},
		AccessMode: &csi.VolumeCapability_AccessMode{Mode: mode},
	}
}
