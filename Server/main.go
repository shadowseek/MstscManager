package main

import (
	"bufio"
	"fmt"
	"io"
	"log"
	"net"
	"os"
	"path/filepath"
	"time"

	"mstsc-manager/config"
	"mstsc-manager/handlers"
	"mstsc-manager/models"

	"github.com/gin-contrib/cors"
	"github.com/gin-gonic/gin"
	"gorm.io/driver/mysql"
	"gorm.io/gorm"
)

// initLogger 初始化日志：同时输出到控制台和文件
func initLogger() *os.File {
	exePath, _ := os.Executable()
	logPath := filepath.Join(filepath.Dir(exePath), "server.log")
	logFile, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0666)
	if err != nil {
		log.Printf("WARNING: 无法创建日志文件 %s: %v", logPath, err)
		return nil
	}
	// 同时写入控制台和文件
	multiWriter := io.MultiWriter(os.Stdout, logFile)
	log.SetOutput(multiWriter)
	gin.DefaultWriter = multiWriter
	gin.DefaultErrorWriter = io.MultiWriter(os.Stderr, logFile)
	log.Printf("日志文件: %s", logPath)
	return logFile
}

// fatalExit 打印错误信息并等待用户按键后退出（防止窗口一闪而过）
func fatalExit(format string, v ...interface{}) {
	log.Printf("ERROR: "+format, v...)
	fmt.Println("\n按回车键退出...")
	bufio.NewReader(os.Stdin).ReadBytes('\n')
	os.Exit(1)
}

func main() {
	// 初始化日志（同时输出到控制台和 server.log 文件）
	if logFile := initLogger(); logFile != nil {
		defer logFile.Close()
	}

	// 加载配置
	cfg, err := config.LoadConfig("config.json")
	if err != nil {
		fatalExit("加载配置失败: %v", err)
	}

	// 连接数据库
	db, err := gorm.Open(mysql.Open(cfg.DSN()), &gorm.Config{})
	if err != nil {
		fatalExit("连接数据库失败: %v\n请确保MySQL已启动且数据库 %s 已创建", err, cfg.Database.DBName)
	}

	// 自动迁移（建表）
	if err := db.AutoMigrate(&models.RemoteConnection{}); err != nil {
		fatalExit("数据库迁移失败: %v", err)
	}
	log.Println("数据库连接成功，表迁移完成")

	// 初始化 Gin
	gin.SetMode(gin.ReleaseMode)
	r := gin.New()
	r.Use(gin.Recovery())

	// 自定义请求日志中间件 - 显示客户端IP、请求详情、状态码、耗时
	r.Use(func(c *gin.Context) {
		start := time.Now()
		clientIP := c.ClientIP()
		method := c.Request.Method
		path := c.Request.URL.Path

		c.Next()

		latency := time.Since(start)
		statusCode := c.Writer.Status()

		// 根据状态码设置日志级别标记
		statusTag := "✓"
		if statusCode >= 400 && statusCode < 500 {
			statusTag = "✗"
		} else if statusCode >= 500 {
			statusTag = "ERROR"
		}

		log.Printf("%s | %3d | %12v | %-15s | %-7s %s",
			statusTag, statusCode, latency, clientIP, method, path)
	})

	// CORS 跨域
	r.Use(cors.New(cors.Config{
		AllowOrigins:     []string{"*"},
		AllowMethods:     []string{"GET", "POST", "PUT", "DELETE", "OPTIONS"},
		AllowHeaders:     []string{"Origin", "Content-Type", "Authorization"},
		AllowCredentials: true,
	}))

	// 静态文件 - Web管理页面
	r.StaticFile("/", "./static/index.html")
	r.StaticFile("/index.html", "./static/index.html")
	r.Static("/static", "./static")

	// API 路由
	h := handlers.NewHandler(db)
	api := r.Group("/api")
	{
		api.GET("/connections", h.GetConnections)
		api.GET("/connections/:id", h.GetConnection)
		api.POST("/connections", h.CreateConnection)
		api.PUT("/connections/:id", h.UpdateConnection)
		api.DELETE("/connections/:id", h.DeleteConnection)
	}

	addr := fmt.Sprintf(":%s", cfg.Server.Port)
	log.Printf("服务器启动在 http://localhost%s", addr)

	// 获取本机IP，方便外部访问
	localIP := getLocalIP()
	if localIP != "" {
		log.Printf("局域网访问: http://%s%s", localIP, addr)
	}
	log.Printf("Web管理页面: http://localhost%s", addr)
	log.Printf("API地址: http://localhost%s/api/connections", addr)
	log.Println("提示: 外部访问请确保防火墙已放行端口", cfg.Server.Port)
	log.Println("========================================")
	log.Println("服务器运行中，等待连接...")
	log.Println("========================================")

	if err := r.Run(addr); err != nil {
		fatalExit("服务器启动失败: %v", err)
	}
}

// getLocalIP 获取本机局域网IP地址
func getLocalIP() string {
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		return ""
	}
	for _, addr := range addrs {
		if ipnet, ok := addr.(*net.IPNet); ok && !ipnet.IP.IsLoopback() {
			if ipnet.IP.To4() != nil {
				return ipnet.IP.String()
			}
		}
	}
	return ""
}
