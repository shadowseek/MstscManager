package handlers

import (
	"log"
	"net/http"
	"strconv"

	"mstsc-manager/models"

	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

type Handler struct {
	DB *gorm.DB
}

func NewHandler(db *gorm.DB) *Handler {
	return &Handler{DB: db}
}

// GetConnections 获取所有远程连接配置
func (h *Handler) GetConnections(c *gin.Context) {
	clientIP := c.ClientIP()
	var connections []models.RemoteConnection
	if err := h.DB.Find(&connections).Error; err != nil {
		log.Printf("[ERROR] [%s] 获取连接列表失败: %v", clientIP, err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取列表失败: "+err.Error()))
		return
	}
	log.Printf("[INFO]  [%s] 获取连接列表: %d 条记录", clientIP, len(connections))
	c.JSON(http.StatusOK, models.SuccessResponse(connections))
}

// GetConnection 获取单个远程连接配置
func (h *Handler) GetConnection(c *gin.Context) {
	clientIP := c.ClientIP()
	id, err := strconv.ParseUint(c.Param("id"), 10, 64)
	if err != nil {
		log.Printf("[WARN]  [%s] 获取连接: 无效ID=%s", clientIP, c.Param("id"))
		c.JSON(http.StatusBadRequest, models.ErrorResponse("无效的ID"))
		return
	}

	var conn models.RemoteConnection
	if err := h.DB.First(&conn, id).Error; err != nil {
		log.Printf("[WARN]  [%s] 获取连接: ID=%d 不存在", clientIP, id)
		c.JSON(http.StatusNotFound, models.ErrorResponse("连接配置不存在"))
		return
	}
	log.Printf("[INFO]  [%s] 获取连接: ID=%d, %s (%s)", clientIP, id, conn.Name, conn.IP)
	c.JSON(http.StatusOK, models.SuccessResponse(conn))
}

// CreateConnection 创建远程连接配置
func (h *Handler) CreateConnection(c *gin.Context) {
	var conn models.RemoteConnection
	if err := c.ShouldBindJSON(&conn); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误: "+err.Error()))
		return
	}

	if conn.IP == "" || conn.Username == "" {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("IP和账号不能为空"))
		return
	}

	if conn.Port == 0 {
		conn.Port = 3389
	}
	if conn.Screen == "" {
		conn.Screen = "single"
	}

	if err := h.DB.Create(&conn).Error; err != nil {
		log.Printf("[ERROR] [%s] 创建连接失败: %v", c.ClientIP(), err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("创建失败: "+err.Error()))
		return
	}
	log.Printf("[INFO]  [%s] 创建连接: ID=%d, 名称=%s, IP=%s, 用户=%s", c.ClientIP(), conn.ID, conn.Name, conn.IP, conn.Username)
	c.JSON(http.StatusOK, models.SuccessResponse(conn))
}

// UpdateConnection 更新远程连接配置
func (h *Handler) UpdateConnection(c *gin.Context) {
	id, err := strconv.ParseUint(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("无效的ID"))
		return
	}

	var existing models.RemoteConnection
	if err := h.DB.First(&existing, id).Error; err != nil {
		c.JSON(http.StatusNotFound, models.ErrorResponse("连接配置不存在"))
		return
	}

	var input models.RemoteConnection
	if err := c.ShouldBindJSON(&input); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误: "+err.Error()))
		return
	}

	updates := map[string]interface{}{
		"name":     input.Name,
		"ip":       input.IP,
		"port":     input.Port,
		"username": input.Username,
		"password": input.Password,
		"screen":   input.Screen,
		"remark":   input.Remark,
	}

	if err := h.DB.Model(&existing).Updates(updates).Error; err != nil {
		log.Printf("[ERROR] [%s] 更新连接 ID=%d 失败: %v", c.ClientIP(), id, err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("更新失败: "+err.Error()))
		return
	}

	h.DB.First(&existing, id)
	log.Printf("[INFO]  [%s] 更新连接: ID=%d, 名称=%s, IP=%s", c.ClientIP(), id, existing.Name, existing.IP)
	c.JSON(http.StatusOK, models.SuccessResponse(existing))
}

// DeleteConnection 删除远程连接配置
func (h *Handler) DeleteConnection(c *gin.Context) {
	id, err := strconv.ParseUint(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("无效的ID"))
		return
	}

	if err := h.DB.Delete(&models.RemoteConnection{}, id).Error; err != nil {
		log.Printf("[ERROR] [%s] 删除连接 ID=%d 失败: %v", c.ClientIP(), id, err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("删除失败: "+err.Error()))
		return
	}
	log.Printf("[INFO]  [%s] 删除连接: ID=%d", c.ClientIP(), id)
	c.JSON(http.StatusOK, models.SuccessResponse(nil))
}
