package node

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"sync"

	"github.com/container-storage-interface/spec/lib/go/csi"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/controller"
)

const (
	directoryMode = 0o750
	fileMode      = 0o600
)

type FilesystemUsage struct {
	TotalBytes      int64
	UsedBytes       int64
	AvailableBytes  int64
	TotalInodes     int64
	UsedInodes      int64
	AvailableInodes int64
}

type diskFinder interface {
	Find(ctx context.Context, serial string) (string, error)
	Rescan(device string) error
	Size(device string) (int64, error)
}

type mounter interface {
	IsMounted(path string) (bool, error)
	FormatAndMount(device, target string, options []string) error
	BindMount(source, target string, readOnly bool) error
	Unmount(path string) error
	Device(path string) (string, error)
	Usage(path string) (FilesystemUsage, error)
	Grow(device, path string) error
}

type Service struct {
	csi.UnimplementedNodeServer
	name    string
	disks   diskFinder
	mounter mounter
	mutex   sync.Mutex
}

func NewService(name string, disks diskFinder, mounter mounter) *Service {
	return &Service{name: name, disks: disks, mounter: mounter}
}

func (s *Service) NodeGetInfo(context.Context, *csi.NodeGetInfoRequest) (*csi.NodeGetInfoResponse, error) {
	return &csi.NodeGetInfoResponse{NodeId: s.name}, nil
}

func (s *Service) NodeGetCapabilities(context.Context, *csi.NodeGetCapabilitiesRequest) (*csi.NodeGetCapabilitiesResponse, error) {
	response := &csi.NodeGetCapabilitiesResponse{}
	for _, capability := range []csi.NodeServiceCapability_RPC_Type{
		csi.NodeServiceCapability_RPC_STAGE_UNSTAGE_VOLUME,
		csi.NodeServiceCapability_RPC_EXPAND_VOLUME,
		csi.NodeServiceCapability_RPC_GET_VOLUME_STATS,
	} {
		response.Capabilities = append(response.Capabilities, &csi.NodeServiceCapability{
			Type: &csi.NodeServiceCapability_Rpc{Rpc: &csi.NodeServiceCapability_RPC{Type: capability}},
		})
	}
	return response, nil
}

func (s *Service) NodeStageVolume(ctx context.Context, request *csi.NodeStageVolumeRequest) (*csi.NodeStageVolumeResponse, error) {
	target, capability := request.GetStagingTargetPath(), request.GetVolumeCapability()
	if request.GetVolumeId() == "" || target == "" || capability == nil {
		return nil, status.Error(codes.InvalidArgument, "volume ID, staging path and capability are required")
	}
	if capability.GetBlock() != nil {
		return &csi.NodeStageVolumeResponse{}, nil
	}
	device, err := s.disks.Find(ctx, request.GetPublishContext()[controller.DiskSerialKey])
	if err != nil {
		return nil, status.Error(codes.NotFound, err.Error())
	}

	s.mutex.Lock()
	defer s.mutex.Unlock()
	mounted, err := s.mounter.IsMounted(target)
	if err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if mounted {
		return &csi.NodeStageVolumeResponse{}, nil
	}
	if err := os.MkdirAll(target, directoryMode); err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if err := s.mounter.FormatAndMount(device, target, capability.GetMount().GetMountFlags()); err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	return &csi.NodeStageVolumeResponse{}, nil
}

func (s *Service) NodeUnstageVolume(_ context.Context, request *csi.NodeUnstageVolumeRequest) (*csi.NodeUnstageVolumeResponse, error) {
	if request.GetVolumeId() == "" || request.GetStagingTargetPath() == "" {
		return nil, status.Error(codes.InvalidArgument, "volume ID and staging path are required")
	}
	if err := s.unmount(request.GetStagingTargetPath()); err != nil {
		return nil, err
	}
	return &csi.NodeUnstageVolumeResponse{}, nil
}

func (s *Service) NodePublishVolume(ctx context.Context, request *csi.NodePublishVolumeRequest) (*csi.NodePublishVolumeResponse, error) {
	source, target, capability := request.GetStagingTargetPath(), request.GetTargetPath(), request.GetVolumeCapability()
	if request.GetVolumeId() == "" || source == "" || target == "" || capability == nil {
		return nil, status.Error(codes.InvalidArgument, "volume ID, staging path, target path and capability are required")
	}
	createTarget := createDirectory
	if capability.GetBlock() != nil {
		device, err := s.disks.Find(ctx, request.GetPublishContext()[controller.DiskSerialKey])
		if err != nil {
			return nil, status.Error(codes.NotFound, err.Error())
		}
		source, createTarget = device, createFile
	}

	s.mutex.Lock()
	defer s.mutex.Unlock()
	mounted, err := s.mounter.IsMounted(target)
	if err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if mounted {
		return &csi.NodePublishVolumeResponse{}, nil
	}
	if err := createTarget(target); err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if err := s.mounter.BindMount(source, target, request.GetReadonly()); err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	return &csi.NodePublishVolumeResponse{}, nil
}

func (s *Service) NodeUnpublishVolume(_ context.Context, request *csi.NodeUnpublishVolumeRequest) (*csi.NodeUnpublishVolumeResponse, error) {
	if request.GetVolumeId() == "" || request.GetTargetPath() == "" {
		return nil, status.Error(codes.InvalidArgument, "volume ID and target path are required")
	}
	if err := s.unmount(request.GetTargetPath()); err != nil {
		return nil, err
	}
	return &csi.NodeUnpublishVolumeResponse{}, nil
}

func (s *Service) NodeExpandVolume(_ context.Context, request *csi.NodeExpandVolumeRequest) (*csi.NodeExpandVolumeResponse, error) {
	path := request.GetVolumePath()
	if request.GetVolumeId() == "" || path == "" {
		return nil, status.Error(codes.InvalidArgument, "volume ID and volume path are required")
	}
	info, err := os.Stat(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil, status.Error(codes.NotFound, err.Error())
	}
	if err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if !info.IsDir() {
		return &csi.NodeExpandVolumeResponse{}, nil
	}

	s.mutex.Lock()
	defer s.mutex.Unlock()
	device, err := s.mounter.Device(path)
	if err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if device == "" {
		return nil, status.Errorf(codes.NotFound, "nothing is mounted at %q", path)
	}
	if err := s.disks.Rescan(device); err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if err := s.mounter.Grow(device, path); err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	return &csi.NodeExpandVolumeResponse{}, nil
}

func (s *Service) NodeGetVolumeStats(_ context.Context, request *csi.NodeGetVolumeStatsRequest) (*csi.NodeGetVolumeStatsResponse, error) {
	path := request.GetVolumePath()
	if request.GetVolumeId() == "" || path == "" {
		return nil, status.Error(codes.InvalidArgument, "volume ID and volume path are required")
	}
	info, err := os.Stat(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil, status.Error(codes.NotFound, err.Error())
	}
	if err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	mounted, err := s.mounter.IsMounted(path)
	if err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	if !mounted {
		return nil, status.Errorf(codes.NotFound, "nothing is mounted at %q", path)
	}

	if !info.IsDir() {
		sizeBytes, err := s.disks.Size(path)
		if err != nil {
			return nil, status.Error(codes.Internal, err.Error())
		}
		return &csi.NodeGetVolumeStatsResponse{Usage: []*csi.VolumeUsage{
			{Unit: csi.VolumeUsage_BYTES, Total: sizeBytes},
		}}, nil
	}

	usage, err := s.mounter.Usage(path)
	if err != nil {
		return nil, status.Error(codes.Internal, err.Error())
	}
	return &csi.NodeGetVolumeStatsResponse{Usage: []*csi.VolumeUsage{
		{Unit: csi.VolumeUsage_BYTES, Total: usage.TotalBytes, Used: usage.UsedBytes, Available: usage.AvailableBytes},
		{Unit: csi.VolumeUsage_INODES, Total: usage.TotalInodes, Used: usage.UsedInodes, Available: usage.AvailableInodes},
	}}, nil
}

func (s *Service) unmount(path string) error {
	s.mutex.Lock()
	defer s.mutex.Unlock()
	if err := s.mounter.Unmount(path); err != nil {
		return status.Error(codes.Internal, err.Error())
	}
	return nil
}

func createDirectory(path string) error {
	return os.MkdirAll(path, directoryMode)
}

func createFile(path string) error {
	if err := createDirectory(filepath.Dir(path)); err != nil {
		return err
	}
	file, err := os.OpenFile(path, os.O_CREATE, fileMode)
	if err != nil {
		return err
	}
	return file.Close()
}
