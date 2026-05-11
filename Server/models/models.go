package models

import (
	"time"

	"gorm.io/gorm"
)

// RemoteConnection 远程连接配置模型
type RemoteConnection struct {
	ID        uint           `json:"id" gorm:"primaryKey"`
	GroupID   uint           `json:"group_id" gorm:"default:0;index;comment:所属组别ID"`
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

// User 用户模型
type User struct {
	ID        uint           `json:"id" gorm:"primaryKey"`
	Username  string         `json:"username" gorm:"size:50;uniqueIndex;not null;comment:用户名"`
	Password  string         `json:"-" gorm:"size:255;not null;comment:密码哈希"`
	Role      string         `json:"role" gorm:"size:20;default:user;comment:角色(superadmin/admin/user)"`
	Groups    []Group        `json:"groups" gorm:"many2many:user_groups;"`
	CreatedAt time.Time      `json:"created_at"`
	UpdatedAt time.Time      `json:"updated_at"`
	DeletedAt gorm.DeletedAt `json:"-" gorm:"index"`
}

// TableName 用户表名
func (User) TableName() string {
	return "users"
}

// Group 组别模型
type Group struct {
	ID          uint           `json:"id" gorm:"primaryKey"`
	Name        string         `json:"name" gorm:"size:50;uniqueIndex;not null;comment:组名"`
	Description string         `json:"description" gorm:"size:200;comment:组描述"`
	CreatedAt   time.Time      `json:"created_at"`
	UpdatedAt   time.Time      `json:"updated_at"`
	DeletedAt   gorm.DeletedAt `json:"-" gorm:"index"`
}

// TableName 组别表名
func (Group) TableName() string {
	return "groups"
}

// LoginRequest 登录请求
type LoginRequest struct {
	Username string `json:"username" binding:"required"`
	Password string `json:"password" binding:"required"`
}

// UserRequest 用户创建/更新请求
type UserRequest struct {
	Username string `json:"username" binding:"required"`
	Password string `json:"password"`
	Role     string `json:"role"`
	GroupIDs []uint `json:"group_ids"`
}

// GroupRequest 组别创建/更新请求
type GroupRequest struct {
	Name        string `json:"name" binding:"required"`
	Description string `json:"description"`
}

// BatchConnectionRequest 批量移动/复制连接请求
type BatchConnectionRequest struct {
	ConnectionIDs []uint `json:"connection_ids" binding:"required"`
	TargetGroupID uint   `json:"target_group_id"`
}
