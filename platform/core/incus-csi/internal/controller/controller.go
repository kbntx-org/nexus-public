package controller

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"

	"github.com/container-storage-interface/spec/lib/go/csi"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/incus"
)

const (
	DiskSerialKey = "diskSerial"

	filesystem             = "ext4"
	mebibyte         int64 = 1 << 20
	defaultSizeBytes       = 1024 * mebibyte
)

var accessModes = []csi.VolumeCapability_AccessMode_Mode{
	csi.VolumeCapability_AccessMode_SINGLE_NODE_WRITER,
	csi.VolumeCapability_AccessMode_SINGLE_NODE_SINGLE_WRITER,
	csi.VolumeCapability_AccessMode_SINGLE_NODE_MULTI_WRITER,
}

type volumeStore interface {
	GetVolume(ctx context.Context, name string) (incus.Volume, error)
	CreateVolume(ctx context.Context, name string, sizeBytes int64) error
	GrowVolume(ctx context.Context, name string, sizeBytes int64) error
	DeleteVolume(ctx context.Context, name string) error
	AttachVolume(ctx context.Context, volumeName, instanceName string) (string, error)
	DetachVolume(ctx context.Context, volumeName, instanceName string) error
}

type Service struct {
	csi.UnimplementedControllerServer
	volumes volumeStore
}

func NewService(volumes volumeStore) *Service {
	return &Service{volumes: volumes}
}

func (s *Service) ControllerGetCapabilities(context.Context, *csi.ControllerGetCapabilitiesRequest) (*csi.ControllerGetCapabilitiesResponse, error) {
	response := &csi.ControllerGetCapabilitiesResponse{}
	for _, capability := range []csi.ControllerServiceCapability_RPC_Type{
		csi.ControllerServiceCapability_RPC_CREATE_DELETE_VOLUME,
		csi.ControllerServiceCapability_RPC_PUBLISH_UNPUBLISH_VOLUME,
		csi.ControllerServiceCapability_RPC_EXPAND_VOLUME,
		csi.ControllerServiceCapability_RPC_SINGLE_NODE_MULTI_WRITER,
	} {
		response.Capabilities = append(response.Capabilities, &csi.ControllerServiceCapability{
			Type: &csi.ControllerServiceCapability_Rpc{Rpc: &csi.ControllerServiceCapability_RPC{Type: capability}},
		})
	}
	return response, nil
}

func (s *Service) CreateVolume(ctx context.Context, request *csi.CreateVolumeRequest) (*csi.CreateVolumeResponse, error) {
	name := request.GetName()
	if name == "" || strings.Contains(name, "/") {
		return nil, status.Errorf(codes.InvalidArgument, "invalid volume name %q", name)
	}
	if err := checkCapabilities(request.GetVolumeCapabilities()...); err != nil {
		return nil, status.Error(codes.InvalidArgument, err.Error())
	}
	if request.GetVolumeContentSource() != nil {
		return nil, status.Error(codes.InvalidArgument, "snapshots and clones are not supported")
	}

	required, limit := request.GetCapacityRange().GetRequiredBytes(), request.GetCapacityRange().GetLimitBytes()
	sizeBytes := defaultSizeBytes
	if required > 0 {
		sizeBytes = roundUp(required)
	}
	if limit > 0 && sizeBytes > limit {
		return nil, status.Errorf(codes.OutOfRange, "volume needs %d bytes, over the limit of %d", sizeBytes, limit)
	}

	volume, err := s.volumes.GetVolume(ctx, name)
	if errors.Is(err, incus.ErrNotFound) {
		volume = incus.Volume{Name: name, SizeBytes: sizeBytes}
		err = s.volumes.CreateVolume(ctx, name, sizeBytes)
	}
	if err != nil {
		return nil, toStatus(err)
	}
	if volume.SizeBytes < required || (limit > 0 && volume.SizeBytes > limit) {
		return nil, status.Errorf(codes.AlreadyExists, "volume %q exists with another size", name)
	}
	return &csi.CreateVolumeResponse{Volume: &csi.Volume{VolumeId: name, CapacityBytes: volume.SizeBytes}}, nil
}

func (s *Service) DeleteVolume(ctx context.Context, request *csi.DeleteVolumeRequest) (*csi.DeleteVolumeResponse, error) {
	if request.GetVolumeId() == "" {
		return nil, status.Error(codes.InvalidArgument, "volume ID is required")
	}
	volume, err := s.volumes.GetVolume(ctx, request.GetVolumeId())
	if errors.Is(err, incus.ErrNotFound) {
		return &csi.DeleteVolumeResponse{}, nil
	}
	if err != nil {
		return nil, toStatus(err)
	}
	if len(volume.Instances) > 0 {
		return nil, status.Errorf(codes.FailedPrecondition, "volume %q is attached to %v", volume.Name, volume.Instances)
	}
	if err := s.volumes.DeleteVolume(ctx, volume.Name); err != nil {
		return nil, toStatus(err)
	}
	return &csi.DeleteVolumeResponse{}, nil
}

func (s *Service) ControllerPublishVolume(ctx context.Context, request *csi.ControllerPublishVolumeRequest) (*csi.ControllerPublishVolumeResponse, error) {
	if request.GetVolumeId() == "" || request.GetNodeId() == "" {
		return nil, status.Error(codes.InvalidArgument, "volume ID and node ID are required")
	}
	if request.GetReadonly() {
		return nil, status.Error(codes.InvalidArgument, "read-only attachment is not supported")
	}
	if err := checkCapabilities(request.GetVolumeCapability()); err != nil {
		return nil, status.Error(codes.InvalidArgument, err.Error())
	}
	volume, err := s.volumes.GetVolume(ctx, request.GetVolumeId())
	if err != nil {
		return nil, toStatus(err)
	}
	for _, instance := range volume.Instances {
		if instance != request.GetNodeId() {
			return nil, status.Errorf(codes.FailedPrecondition, "volume %q is attached to %q", volume.Name, instance)
		}
	}
	serial, err := s.volumes.AttachVolume(ctx, volume.Name, request.GetNodeId())
	if err != nil {
		return nil, toStatus(err)
	}
	return &csi.ControllerPublishVolumeResponse{PublishContext: map[string]string{DiskSerialKey: serial}}, nil
}

func (s *Service) ControllerUnpublishVolume(ctx context.Context, request *csi.ControllerUnpublishVolumeRequest) (*csi.ControllerUnpublishVolumeResponse, error) {
	if request.GetVolumeId() == "" || request.GetNodeId() == "" {
		return nil, status.Error(codes.InvalidArgument, "volume ID and node ID are required")
	}
	if err := s.volumes.DetachVolume(ctx, request.GetVolumeId(), request.GetNodeId()); err != nil {
		return nil, toStatus(err)
	}
	return &csi.ControllerUnpublishVolumeResponse{}, nil
}

func (s *Service) ControllerExpandVolume(ctx context.Context, request *csi.ControllerExpandVolumeRequest) (*csi.ControllerExpandVolumeResponse, error) {
	if request.GetVolumeId() == "" || request.GetCapacityRange() == nil {
		return nil, status.Error(codes.InvalidArgument, "volume ID and capacity range are required")
	}
	volume, err := s.volumes.GetVolume(ctx, request.GetVolumeId())
	if err != nil {
		return nil, toStatus(err)
	}
	sizeBytes := max(volume.SizeBytes, roundUp(request.GetCapacityRange().GetRequiredBytes()))
	if sizeBytes > volume.SizeBytes {
		if err := s.volumes.GrowVolume(ctx, volume.Name, sizeBytes); err != nil {
			return nil, toStatus(err)
		}
	}
	return &csi.ControllerExpandVolumeResponse{
		CapacityBytes:         sizeBytes,
		NodeExpansionRequired: request.GetVolumeCapability().GetBlock() == nil,
	}, nil
}

func (s *Service) ValidateVolumeCapabilities(ctx context.Context, request *csi.ValidateVolumeCapabilitiesRequest) (*csi.ValidateVolumeCapabilitiesResponse, error) {
	if request.GetVolumeId() == "" || len(request.GetVolumeCapabilities()) == 0 {
		return nil, status.Error(codes.InvalidArgument, "volume ID and capabilities are required")
	}
	if _, err := s.volumes.GetVolume(ctx, request.GetVolumeId()); err != nil {
		return nil, toStatus(err)
	}
	if err := checkCapabilities(request.GetVolumeCapabilities()...); err != nil {
		return &csi.ValidateVolumeCapabilitiesResponse{Message: err.Error()}, nil
	}
	return &csi.ValidateVolumeCapabilitiesResponse{
		Confirmed: &csi.ValidateVolumeCapabilitiesResponse_Confirmed{VolumeCapabilities: request.GetVolumeCapabilities()},
	}, nil
}

func checkCapabilities(capabilities ...*csi.VolumeCapability) error {
	if len(capabilities) == 0 {
		return errors.New("volume capabilities are required")
	}
	for _, capability := range capabilities {
		mode := capability.GetAccessMode().GetMode()
		if !slices.Contains(accessModes, mode) {
			return fmt.Errorf("access mode %s is not supported", mode)
		}
		// Two Kata pods would mount the disk from two kernels and corrupt it.
		if capability.GetBlock() != nil && mode == csi.VolumeCapability_AccessMode_SINGLE_NODE_MULTI_WRITER {
			return errors.New("volumeMode Block requires the ReadWriteOncePod access mode")
		}
		if requested := capability.GetMount().GetFsType(); requested != "" && requested != filesystem {
			return fmt.Errorf("filesystem %q is not supported", requested)
		}
	}
	return nil
}

func roundUp(sizeBytes int64) int64 {
	return (sizeBytes + mebibyte - 1) / mebibyte * mebibyte
}

func toStatus(err error) error {
	if errors.Is(err, incus.ErrNotFound) {
		return status.Error(codes.NotFound, err.Error())
	}
	return status.Error(codes.Internal, err.Error())
}
