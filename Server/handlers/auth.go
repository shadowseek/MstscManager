package handlers

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"log"
	"net/http"
	"strconv"
	"strings"

	"mstsc-manager/models"

	"github.com/gin-gonic/gin"
)

const passwordSalt = "mstsc_manager_2024"

// HashPassword 使用SHA256+盐值哈希密码
func HashPassword(password string) string {
	h := sha256.New()
	h.Write([]byte(password + passwordSalt))
	return hex.EncodeToString(h.Sum(nil))
}

// CheckPassword 验证密码
func CheckPassword(password, hash string) bool {
	return HashPassword(password) == hash
}

// getUserGroupIDs 获取用户的所有组别ID
func getUserGroupIDs(user models.User) []uint {
	var ids []uint
	for _, g := range user.Groups {
		ids = append(ids, g.ID)
	}
	return ids
}

// filterGroupIDs 过滤group IDs，只保留在allowed列表中的
func filterGroupIDs(wanted, allowed []uint) []uint {
	allowedMap := make(map[uint]bool)
	for _, id := range allowed {
		allowedMap[id] = true
	}
	var result []uint
	for _, id := range wanted {
		if allowedMap[id] {
			result = append(result, id)
		}
	}
	return result
}

// AuthMiddleware Basic Auth 认证中间件
func (h *Handler) AuthMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		authHeader := c.GetHeader("Authorization")
		if authHeader == "" || !strings.HasPrefix(authHeader, "Basic ") {
			c.JSON(http.StatusUnauthorized, models.ErrorResponse("需要认证"))
			c.Abort()
			return
		}

		decoded, err := base64.StdEncoding.DecodeString(authHeader[6:])
		if err != nil {
			c.JSON(http.StatusUnauthorized, models.ErrorResponse("认证信息格式错误"))
			c.Abort()
			return
		}

		parts := strings.SplitN(string(decoded), ":", 2)
		if len(parts) != 2 {
			c.JSON(http.StatusUnauthorized, models.ErrorResponse("认证信息格式错误"))
			c.Abort()
			return
		}

		username, password := parts[0], parts[1]

		var user models.User
		if err := h.DB.Preload("Groups").Where("username = ?", username).First(&user).Error; err != nil {
			c.JSON(http.StatusUnauthorized, models.ErrorResponse("用户名或密码错误"))
			c.Abort()
			return
		}

		if !CheckPassword(password, user.Password) {
			c.JSON(http.StatusUnauthorized, models.ErrorResponse("用户名或密码错误"))
			c.Abort()
			return
		}

		c.Set("current_user", user)
		c.Next()
	}
}

// AdminMiddleware 管理员权限中间件（superadmin 和 admin 均可通过）
func (h *Handler) AdminMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		userVal, exists := c.Get("current_user")
		if !exists {
			c.JSON(http.StatusUnauthorized, models.ErrorResponse("需要认证"))
			c.Abort()
			return
		}
		user := userVal.(models.User)
		if user.Role != "admin" && user.Role != "superadmin" {
			c.JSON(http.StatusForbidden, models.ErrorResponse("需要管理员权限"))
			c.Abort()
			return
		}
		c.Next()
	}
}

// Login 用户登录
func (h *Handler) Login(c *gin.Context) {
	var req models.LoginRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误: 请提供用户名和密码"))
		return
	}

	var user models.User
	if err := h.DB.Preload("Groups").Where("username = ?", req.Username).First(&user).Error; err != nil {
		log.Printf("[WARN]  [%s] 登录失败: 用户 %s 不存在", c.ClientIP(), req.Username)
		c.JSON(http.StatusUnauthorized, models.ErrorResponse("用户名或密码错误"))
		return
	}

	if !CheckPassword(req.Password, user.Password) {
		log.Printf("[WARN]  [%s] 登录失败: 用户 %s 密码错误", c.ClientIP(), req.Username)
		c.JSON(http.StatusUnauthorized, models.ErrorResponse("用户名或密码错误"))
		return
	}

	log.Printf("[INFO]  [%s] 用户登录成功: %s (role=%s, groups=%v)", c.ClientIP(), user.Username, user.Role, getUserGroupIDs(user))
	c.JSON(http.StatusOK, models.SuccessResponse(user))
}

// GetUsers 获取用户列表（admin只能看到共享组别的用户）
func (h *Handler) GetUsers(c *gin.Context) {
	userVal, _ := c.Get("current_user")
	currentUser := userVal.(models.User)

	var users []models.User
	if currentUser.Role == "superadmin" {
		if err := h.DB.Preload("Groups").Find(&users).Error; err != nil {
			log.Printf("[ERROR] [%s] 获取用户列表失败: %v", c.ClientIP(), err)
			c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取用户列表失败"))
			return
		}
	} else {
		// admin 只能看到与自己共享组别的用户
		adminGroupIDs := getUserGroupIDs(currentUser)
		if len(adminGroupIDs) > 0 {
			if err := h.DB.Preload("Groups").
				Where("id IN (SELECT user_id FROM user_groups WHERE group_id IN ?)", adminGroupIDs).
				Find(&users).Error; err != nil {
				log.Printf("[ERROR] [%s] 获取用户列表失败: %v", c.ClientIP(), err)
				c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取用户列表失败"))
				return
			}
		}
	}
	log.Printf("[INFO]  [%s] 获取用户列表: %d 个用户 (role=%s, groups=%v)", c.ClientIP(), len(users), currentUser.Role, getUserGroupIDs(currentUser))
	c.JSON(http.StatusOK, models.SuccessResponse(users))
}

// CreateUser 创建用户
func (h *Handler) CreateUser(c *gin.Context) {
	var req models.UserRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误"))
		return
	}

	if req.Password == "" {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("密码不能为空"))
		return
	}
	if req.Role == "" {
		req.Role = "user"
	}

	// 权限检查：不能创建 superadmin
	if req.Role == "superadmin" {
		c.JSON(http.StatusForbidden, models.ErrorResponse("不能创建超级管理员"))
		return
	}

	// admin 只能创建普通用户，不能创建管理员
	currentUserVal, _ := c.Get("current_user")
	currentUser := currentUserVal.(models.User)
	if currentUser.Role == "admin" && req.Role == "admin" {
		c.JSON(http.StatusForbidden, models.ErrorResponse("管理员不能创建其他管理员，请联系超级管理员"))
		return
	}

	// 确定新用户的组别
	groupIDs := req.GroupIDs
	if currentUser.Role == "admin" {
		adminGroupIDs := getUserGroupIDs(currentUser)
		if len(groupIDs) == 0 {
			groupIDs = adminGroupIDs // 默认分配管理员的所有组
		} else {
			groupIDs = filterGroupIDs(groupIDs, adminGroupIDs) // 只允许管理员自己的组
			if len(groupIDs) == 0 {
				groupIDs = adminGroupIDs
			}
		}
	}

	user := models.User{
		Username: req.Username,
		Password: HashPassword(req.Password),
		Role:     req.Role,
	}

	if err := h.DB.Create(&user).Error; err != nil {
		if strings.Contains(err.Error(), "Duplicate") || strings.Contains(err.Error(), "duplicate") {
			c.JSON(http.StatusBadRequest, models.ErrorResponse("用户名已存在"))
			return
		}
		log.Printf("[ERROR] [%s] 创建用户失败: %v", c.ClientIP(), err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("创建用户失败"))
		return
	}

	// 设置用户组别
	if len(groupIDs) > 0 {
		var groups []models.Group
		h.DB.Where("id IN ?", groupIDs).Find(&groups)
		h.DB.Model(&user).Association("Groups").Replace(groups)
	}

	// 重新加载用户（含组别）
	h.DB.Preload("Groups").First(&user, user.ID)
	log.Printf("[INFO]  [%s] 创建用户: ID=%d, %s (role=%s, groups=%v)", c.ClientIP(), user.ID, user.Username, user.Role, getUserGroupIDs(user))
	c.JSON(http.StatusOK, models.SuccessResponse(user))
}

// UpdateUser 更新用户
func (h *Handler) UpdateUser(c *gin.Context) {
	id, err := strconv.ParseUint(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("无效的ID"))
		return
	}

	var existing models.User
	if err := h.DB.Preload("Groups").First(&existing, id).Error; err != nil {
		c.JSON(http.StatusNotFound, models.ErrorResponse("用户不存在"))
		return
	}

	var req models.UserRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误"))
		return
	}

	currentUserVal, _ := c.Get("current_user")
	currentUser := currentUserVal.(models.User)

	// 不能将角色设置为 superadmin
	if req.Role == "superadmin" {
		c.JSON(http.StatusForbidden, models.ErrorResponse("不能设置超级管理员角色"))
		return
	}

	// superadmin 不能被降级
	if existing.Role == "superadmin" && req.Role != "superadmin" {
		// 只允许超管自己改密码和用户名，但角色不能变
		if currentUser.ID != existing.ID {
			c.JSON(http.StatusForbidden, models.ErrorResponse("不能修改超级管理员"))
			return
		}
		req.Role = "superadmin" // 强制保留 superadmin 角色
	}

	// admin 不能修改其他 admin 或 superadmin
	if currentUser.Role == "admin" {
		if existing.Role == "admin" || existing.Role == "superadmin" {
			c.JSON(http.StatusForbidden, models.ErrorResponse("管理员不能修改其他管理员"))
			return
		}
		// admin 不能将用户提升为 admin
		if req.Role == "admin" {
			c.JSON(http.StatusForbidden, models.ErrorResponse("管理员不能提升用户为管理员，请联系超级管理员"))
			return
		}
	}

	updates := map[string]interface{}{
		"username": req.Username,
		"role":     req.Role,
	}
	if req.Password != "" {
		updates["password"] = HashPassword(req.Password)
	}

	if err := h.DB.Model(&existing).Updates(updates).Error; err != nil {
		if strings.Contains(err.Error(), "Duplicate") || strings.Contains(err.Error(), "duplicate") {
			c.JSON(http.StatusBadRequest, models.ErrorResponse("用户名已存在"))
			return
		}
		log.Printf("[ERROR] [%s] 更新用户 ID=%d 失败: %v", c.ClientIP(), id, err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("更新用户失败"))
		return
	}

	// 更新用户组别
	var finalGroupIDs []uint
	if currentUser.Role == "admin" {
		adminGroupIDs := getUserGroupIDs(currentUser)
		// 保留用户在管理员组之外的组别
		for _, g := range existing.Groups {
			isAdminGroup := false
			for _, agid := range adminGroupIDs {
				if g.ID == agid {
					isAdminGroup = true
					break
				}
			}
			if !isAdminGroup {
				finalGroupIDs = append(finalGroupIDs, g.ID)
			}
		}
		// 添加管理员选择的组别（仅限管理员自己的组）
		desiredFromAdmin := filterGroupIDs(req.GroupIDs, adminGroupIDs)
		finalGroupIDs = append(finalGroupIDs, desiredFromAdmin...)
	} else {
		// 超管直接使用请求的组别
		finalGroupIDs = req.GroupIDs
	}

	var groups []models.Group
	if len(finalGroupIDs) > 0 {
		h.DB.Where("id IN ?", finalGroupIDs).Find(&groups)
	}
	h.DB.Model(&existing).Association("Groups").Replace(groups)

	h.DB.Preload("Groups").First(&existing, id)
	log.Printf("[INFO]  [%s] 更新用户: ID=%d, %s (role=%s, groups=%v)", c.ClientIP(), id, existing.Username, existing.Role, getUserGroupIDs(existing))
	c.JSON(http.StatusOK, models.SuccessResponse(existing))
}

// DeleteUser 删除用户
func (h *Handler) DeleteUser(c *gin.Context) {
	id, err := strconv.ParseUint(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("无效的ID"))
		return
	}

	var target models.User
	if err := h.DB.First(&target, id).Error; err != nil {
		c.JSON(http.StatusNotFound, models.ErrorResponse("用户不存在"))
		return
	}

	// 不能删除超级管理员
	if target.Role == "superadmin" {
		c.JSON(http.StatusForbidden, models.ErrorResponse("不能删除超级管理员"))
		return
	}

	// 不能删除当前登录用户
	currentUserVal, _ := c.Get("current_user")
	currentUser := currentUserVal.(models.User)
	if currentUser.ID == uint(id) {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("不能删除当前登录用户"))
		return
	}

	// admin 不能删除其他 admin
	if currentUser.Role == "admin" && target.Role == "admin" {
		c.JSON(http.StatusForbidden, models.ErrorResponse("管理员不能删除其他管理员，请联系超级管理员"))
		return
	}

	// 清除用户组别关联
	h.DB.Model(&target).Association("Groups").Clear()

	if err := h.DB.Delete(&models.User{}, id).Error; err != nil {
		log.Printf("[ERROR] [%s] 删除用户 ID=%d 失败: %v", c.ClientIP(), id, err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("删除用户失败"))
		return
	}

	log.Printf("[INFO]  [%s] 删除用户: ID=%d", c.ClientIP(), id)
	c.JSON(http.StatusOK, models.SuccessResponse(nil))
}

// SuperadminMiddleware 超级管理员权限中间件
func (h *Handler) SuperadminMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		userVal, exists := c.Get("current_user")
		if !exists {
			c.JSON(http.StatusUnauthorized, models.ErrorResponse("需要认证"))
			c.Abort()
			return
		}
		user := userVal.(models.User)
		if user.Role != "superadmin" {
			c.JSON(http.StatusForbidden, models.ErrorResponse("需要超级管理员权限"))
			c.Abort()
			return
		}
		c.Next()
	}
}

// ========== 组别管理 ==========

// GetGroups 获取所有组别
func (h *Handler) GetGroups(c *gin.Context) {
	var groups []models.Group
	if err := h.DB.Find(&groups).Error; err != nil {
		log.Printf("[ERROR] [%s] 获取组别列表失败: %v", c.ClientIP(), err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("获取组别列表失败"))
		return
	}

	// 构建带统计信息的响应
	type GroupInfo struct {
		models.Group
		UserCount       int64 `json:"user_count"`
		ConnectionCount int64 `json:"connection_count"`
	}
	var result []GroupInfo
	for _, g := range groups {
		var uc, cc int64
		h.DB.Table("user_groups").
			Joins("JOIN users ON users.id = user_groups.user_id AND users.deleted_at IS NULL").
			Where("user_groups.group_id = ?", g.ID).Count(&uc)
		h.DB.Model(&models.RemoteConnection{}).Where("group_id = ?", g.ID).Count(&cc)
		result = append(result, GroupInfo{Group: g, UserCount: uc, ConnectionCount: cc})
	}

	log.Printf("[INFO]  [%s] 获取组别列表: %d 个组", c.ClientIP(), len(groups))
	c.JSON(http.StatusOK, models.SuccessResponse(result))
}

// CreateGroup 创建组别（仅超管）
func (h *Handler) CreateGroup(c *gin.Context) {
	var req models.GroupRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误"))
		return
	}

	group := models.Group{
		Name:        req.Name,
		Description: req.Description,
	}

	if err := h.DB.Create(&group).Error; err != nil {
		if strings.Contains(err.Error(), "Duplicate") || strings.Contains(err.Error(), "duplicate") {
			c.JSON(http.StatusBadRequest, models.ErrorResponse("组名已存在"))
			return
		}
		log.Printf("[ERROR] [%s] 创建组别失败: %v", c.ClientIP(), err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("创建组别失败"))
		return
	}

	log.Printf("[INFO]  [%s] 创建组别: ID=%d, %s", c.ClientIP(), group.ID, group.Name)
	c.JSON(http.StatusOK, models.SuccessResponse(group))
}

// UpdateGroup 更新组别（仅超管）
func (h *Handler) UpdateGroup(c *gin.Context) {
	id, err := strconv.ParseUint(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("无效的ID"))
		return
	}

	var existing models.Group
	if err := h.DB.First(&existing, id).Error; err != nil {
		c.JSON(http.StatusNotFound, models.ErrorResponse("组别不存在"))
		return
	}

	var req models.GroupRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("参数错误"))
		return
	}

	updates := map[string]interface{}{
		"name":        req.Name,
		"description": req.Description,
	}

	if err := h.DB.Model(&existing).Updates(updates).Error; err != nil {
		if strings.Contains(err.Error(), "Duplicate") || strings.Contains(err.Error(), "duplicate") {
			c.JSON(http.StatusBadRequest, models.ErrorResponse("组名已存在"))
			return
		}
		log.Printf("[ERROR] [%s] 更新组别 ID=%d 失败: %v", c.ClientIP(), id, err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("更新组别失败"))
		return
	}

	h.DB.First(&existing, id)
	log.Printf("[INFO]  [%s] 更新组别: ID=%d, %s", c.ClientIP(), id, existing.Name)
	c.JSON(http.StatusOK, models.SuccessResponse(existing))
}

// DeleteGroup 删除组别（仅超管）
func (h *Handler) DeleteGroup(c *gin.Context) {
	id, err := strconv.ParseUint(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("无效的ID"))
		return
	}

	// 检查是否有用户或连接仍属于此组
	var userCount int64
	h.DB.Table("user_groups").
		Joins("JOIN users ON users.id = user_groups.user_id AND users.deleted_at IS NULL").
		Where("user_groups.group_id = ?", id).Count(&userCount)
	if userCount > 0 {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("该组下仍有用户，请先移除"))
		return
	}

	var connCount int64
	h.DB.Model(&models.RemoteConnection{}).Where("group_id = ?", id).Count(&connCount)
	if connCount > 0 {
		c.JSON(http.StatusBadRequest, models.ErrorResponse("该组下仍有连接，请先移除"))
		return
	}

	if err := h.DB.Delete(&models.Group{}, id).Error; err != nil {
		log.Printf("[ERROR] [%s] 删除组别 ID=%d 失败: %v", c.ClientIP(), id, err)
		c.JSON(http.StatusInternalServerError, models.ErrorResponse("删除组别失败"))
		return
	}

	log.Printf("[INFO]  [%s] 删除组别: ID=%d", c.ClientIP(), id)
	c.JSON(http.StatusOK, models.SuccessResponse(nil))
}
