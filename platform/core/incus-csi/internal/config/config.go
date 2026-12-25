package config

import "github.com/caarlos0/env/v11"

type Mode string

const (
	ModeController Mode = "controller"
	ModeNode       Mode = "node"
)

type Config struct {
	Mode                   Mode   `env:"MODE,required"`
	SocketPath             string `env:"SOCKET_PATH" envDefault:"/csi/csi.sock"`
	NodeName               string `env:"NODE_NAME"`
	IncusURL               string `env:"INCUS_URL"`
	IncusProject           string `env:"INCUS_PROJECT"`
	IncusPool              string `env:"INCUS_POOL"`
	IncusClientCertificate string `env:"INCUS_CLIENT_CERTIFICATE"`
	IncusClientKey         string `env:"INCUS_CLIENT_KEY"`
}

func Load() (Config, error) {
	return env.ParseAs[Config]()
}
