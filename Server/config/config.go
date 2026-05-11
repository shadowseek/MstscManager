package config

import (
	"encoding/json"
	"os"
)

type Config struct {
	Server   ServerConfig   `json:"server"`
	Admin    AdminConfig    `json:"admin"`
	Database DatabaseConfig `json:"database"`
	MySQL    MySQLConfig    `json:"mysql"`
}

type AdminConfig struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

type MySQLConfig struct {
	Path string `json:"path"`
}

type ServerConfig struct {
	Port string `json:"port"`
}

type DatabaseConfig struct {
	Host     string `json:"host"`
	Port     string `json:"port"`
	User     string `json:"user"`
	Password string `json:"password"`
	DBName   string `json:"dbname"`
}

func DefaultConfig() *Config {
	return &Config{
		Server: ServerConfig{
			Port: "18080",
		},
		Admin: AdminConfig{
			Username: "admin",
			Password: "admin123",
		},
		Database: DatabaseConfig{
			Host:     "127.0.0.1",
			Port:     "3306",
			User:     "root",
			Password: "123456",
			DBName:   "mstsc_manager",
		},
	}
}

func LoadConfig(path string) (*Config, error) {
	cfg := DefaultConfig()

	file, err := os.Open(path)
	if err != nil {
		if os.IsNotExist(err) {
			// 配置文件不存在，使用默认配置并创建配置文件
			data, _ := json.MarshalIndent(cfg, "", "  ")
			os.WriteFile(path, data, 0644)
			return cfg, nil
		}
		return nil, err
	}
	defer file.Close()

	decoder := json.NewDecoder(file)
	if err := decoder.Decode(cfg); err != nil {
		return nil, err
	}

	return cfg, nil
}

func (c *Config) DSN() string {
	return c.Database.User + ":" + c.Database.Password +
		"@tcp(" + c.Database.Host + ":" + c.Database.Port + ")/" +
		c.Database.DBName + "?charset=utf8mb4&parseTime=True&loc=Local"
}
