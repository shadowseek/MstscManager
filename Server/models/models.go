package models

import (
	"time"

	"gorm.io/gorm"
)

// RemoteConnection 远程连接配置模型
type RemoteConnection struct {
	ID        uint           `json:"id" gorm:"primaryKey"`
	Name      string         `json:"name" gorm:"size:100;not null;comment:连接名称"`
	IP        string         `json:"ip" gorm:"size:50;not null;comment:远程IP地址"`
	Port      int            `json:"port" gorm:"default:3389;comment:远程端口"`
	Username  string         `json:"username" gorm:"size:100;not null;comment:登录账号"`
	Password  string         `json:"password" gorm:"size:255;not null;comment:登录密码"`
	Screen    string         `json:"screen" gorm:"size:20;default:single;comment:屏幕模式(single/dual/fullscreen)"`
	Remark    string         `json:"remark" gorm:"size:500;comment:备注"`
	CreatedAt time.Time      `json:"created_at"`
	UpdatedAt time.Time      `json:"updated_at"`
	DeletedAt gorm.DeletedAt `json:"-" gorm:"index"`
}

// TableName 表名
func (RemoteConnection) TableName() string {
	return "remote_connections"
}

// APIResponse 统一API响应
type APIResponse struct {
	Code    int         `json:"code"`
	Message string      `json:"message"`
	Data    interface{} `json:"data,omitempty"`
}

func SuccessResponse(data interface{}) APIResponse {
	return APIResponse{
		Code:    0,
		Message: "success",
		Data:    data,
	}
}

func ErrorResponse(msg string) APIResponse {
	return APIResponse{
		Code:    -1,
		Message: msg,
	}
}
