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

// GetConnections 获取远程连接配置（按用户组别过滤）
func (h *Handler) GetConnections(c *gin.Context) {
	clientIP := c.ClientIP()

	// 获取当前用户
	userVal, _ := c.Get("current_user")
	currentUser := userVal.(models.User)

	var connections []models.RemoteConnection

	if currentUser.Role == "superadmin" {
		// 超管支持 group_id 查询参数筛选
		groupFilter := c.Query("group_id")
		if groupFilter != "" {
			gid, _ := strconv.ParseUint(groupFilter, 10, 64)
			if err := h.DB.Where("group_id = ?", gid).Find(&connections).Error; err != nil {
				log.Printf("[ERROR] [%s] 获取连接列表失败: %v", clientIP, err)
				c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取列表失败: "+err.Error()))
				return
			}
		} else {
			// 不带参数则返回所有
			if err := h.DB.Find(&connections).Error; err != nil {
				log.Printf("[ERROR] [%s] 获取连接列表失败: %v", clientIP, err)
				c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取列表失败: "+err.Error()))
				return
			}
		}
	} else {
		// 非超管：获取用户所有组的连接
		groupIDs := getUserGroupIDs(currentUser)
		if len(groupIDs) == 0 {
			// 未分组用户只能看到未分组的连接
			if err := h.DB.Where("group_id = 0").Find(&connections).Error; err != nil {
				log.Printf("[ERROR] [%s] 获取连接列表失败: %v", clientIP, err)
				c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取列表失败: "+err.Error()))
				return
			}
		} else {
			// 获取所有所属组的连接
			if err := h.DB.Where("group_id IN ?", groupIDs).Find(&connections).Error; err != nil {
				log.Printf("[ERROR] [%s] 获取连接列表失败: %v", clientIP, err)
				c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取列表失败: "+err.Error()))
				return
			}
		}
	}

	log.Printf("[INFO]  [%s] 获取连接列表: %d 条记录 (user=%s, groups=%v)", clientIP, len(connections), currentUser.Username, getUserGroupIDs(currentUser))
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

	// 非超管：验证 group_id 在用户所属组内
	userVal, _ := c.Get("current_user")
	currentUser := userVal.(models.User)
	if currentUser.Role != "superadmin" {
		groupIDs := getUserGroupIDs(currentUser)
		if len(groupIDs) == 0 {
			conn.GroupID = 0
		} else if len(groupIDs) == 1 {
			conn.GroupID = groupIDs[0]
		} else {
			// 多组用户：验证提交的 group_id
			valid := false
			for _, gid := range groupIDs {
				if conn.GroupID == gid {
					valid = true
					break
				}
			}
			if !valid {
				conn.GroupID = groupIDs[0]
			}
		}
	}
	// 如果超管没有指定group_id(为0)，保持为0表示未分组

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

	// 超管可以修改连接的组别，多组非超管也可以在自己的组间移动
	userVal, _ := c.Get("current_user")
	currentUser := userVal.(models.User)
	if currentUser.Role == "superadmin" {
		updates["group_id"] = input.GroupID
	} else {
		groupIDs := getUserGroupIDs(currentUser)
		if len(groupIDs) > 1 {
			for _, gid := range groupIDs {
				if input.GroupID == gid {
					updates["group_id"] = input.GroupID
					break
				}
			}
		}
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

// BatchMoveConnections 批量移动连接到目标组
func (h *Handler) BatchMoveConnections(c *gin.Context) {
	var req models.BatchConnectionRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误"))
		return
	}
	if len(req.ConnectionIDs) == 0 {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("请选择要移动的连接"))
		return
	}

	result := h.DB.Model(&models.RemoteConnection{}).Where("id IN ?", req.ConnectionIDs).
		Update("group_id", req.TargetGroupID)
	if result.Error != nil {
		log.Printf("[ERROR] [%s] 批量移动连接失败: %v", c.ClientIP(), result.Error)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("移动失败"))
		return
	}
	log.Printf("[INFO]  [%s] 批量移动 %d 条连接到组 %d", c.ClientIP(), result.RowsAffected, req.TargetGroupID)
	c.JSON(http.StatusOK, models.SuccessResponse(map[string]int64{"moved": result.RowsAffected}))
}

// BatchCopyConnections 批量复制连接到目标组
func (h *Handler) BatchCopyConnections(c *gin.Context) {
	var req models.BatchConnectionRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误"))
		return
	}
	if len(req.ConnectionIDs) == 0 {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("请选择要复制的连接"))
		return
	}

	var originals []models.RemoteConnection
	if err := h.DB.Where("id IN ?", req.ConnectionIDs).Find(&originals).Error; err != nil {
		log.Printf("[ERROR] [%s] 批量复制查询失败: %v", c.ClientIP(), err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("复制失败"))
		return
	}

	var copies []models.RemoteConnection
	for _, conn := range originals {
		copied := models.RemoteConnection{
			GroupID:  req.TargetGroupID,
			Name:     conn.Name,
			IP:       conn.IP,
			Port:     conn.Port,
			Username: conn.Username,
			Password: conn.Password,
			Screen:   conn.Screen,
			Remark:   conn.Remark,
		}
		copies = append(copies, copied)
	}

	if err := h.DB.Create(&copies).Error; err != nil {
		log.Printf("[ERROR] [%s] 批量复制连接失败: %v", c.ClientIP(), err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("复制失败"))
		return
	}
	log.Printf("[INFO]  [%s] 批量复制 %d 条连接到组 %d", c.ClientIP(), len(copies), req.TargetGroupID)
	c.JSON(http.StatusOK, models.SuccessResponse(map[string]int{"copied": len(copies)}))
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
