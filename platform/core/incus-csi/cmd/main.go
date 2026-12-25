package main

import (
	"context"
	"log/slog"
	"os"
	"os/signal"
	"syscall"

	"github.com/container-storage-interface/spec/lib/go/csi"

	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/config"
	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/controller"
	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/driver"
	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/incus"
	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/node"
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	cfg, err := config.Load()
	if err != nil {
		logger.Error("failed to load configuration", "error", err)
		os.Exit(1)
	}

	server := driver.NewServer(logger)
	switch cfg.Mode {
	case config.ModeController:
		client, err := incus.Connect(incus.Options{
			URL:               cfg.IncusURL,
			Project:           cfg.IncusProject,
			Pool:              cfg.IncusPool,
			ClientCertificate: cfg.IncusClientCertificate,
			ClientKey:         cfg.IncusClientKey,
		})
		if err != nil {
			logger.Error("failed to connect to Incus", "error", err)
			os.Exit(1)
		}
		csi.RegisterControllerServer(server, controller.NewService(client))
	case config.ModeNode:
		disks := node.NewSystemDisks("/sys", "/dev")
		csi.RegisterNodeServer(server, node.NewService(cfg.NodeName, disks, node.NewSystemMounter()))
	default:
		logger.Error("unknown mode", "mode", cfg.Mode)
		os.Exit(1)
	}

	logger.Info("starting driver", "mode", cfg.Mode)
	if err := driver.Serve(ctx, server, cfg.SocketPath); err != nil {
		logger.Error("problem running driver", "error", err)
		os.Exit(1)
	}
}
