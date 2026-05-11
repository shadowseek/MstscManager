"""登录对话框模块"""

import logging
import tkinter as tk
from tkinter import ttk

logger = logging.getLogger("MstscClient")


class LoginDialog:
    """登录对话框 - 启动时弹出，验证用户身份
    
    行为：
    - 配置中有 server_url + auth_username + auth_password → 自动登录
    - 配置中有 server_url 但无凭据 → 显示登录界面
    - 用户可点击"跳过登录"直接进入主界面（仅本地连接可用）
    """

    # 跳过登录的特殊标记
    SKIP_LOGIN = "__SKIP__"

    def __init__(self, root, api, config):
        self.api = api
        self.config = config
        self.result = None

        self.dialog = tk.Toplevel(root)
        self.dialog.title("登录 - 远程连接管理器")
        self.dialog.geometry("420x400")
        self.dialog.resizable(False, False)
        self.dialog.protocol("WM_DELETE_WINDOW", self._on_close)

        # 居中显示
        self.dialog.update_idletasks()
        x = (self.dialog.winfo_screenwidth() - 420) // 2
        y = (self.dialog.winfo_screenheight() - 400) // 2
        self.dialog.geometry(f"420x400+{x}+{y}")

        # 确保窗口可见并置顶
        self.dialog.lift()
        self.dialog.attributes('-topmost', True)
        self.dialog.after(500, lambda: self.dialog.attributes('-topmost', False))
        self.dialog.focus_force()
        self.dialog.grab_set()

        self._build_ui()
        self._fill_saved_data()

    def _build_ui(self):
        """构建登录界面"""
        # 标题
        title_frame = ttk.Frame(self.dialog, padding=(20, 18, 20, 5))
        title_frame.pack(fill=tk.X)
        ttk.Label(title_frame, text="🖥️ 远程连接管理器",
                  font=("Microsoft YaHei", 16, "bold")).pack()
        ttk.Label(title_frame, text="输入服务器地址和凭据登录，或跳过仅使用本地连接",
                  font=("Microsoft YaHei", 9), foreground="gray").pack(pady=(5, 0))

        # 表单
        form_frame = ttk.Frame(self.dialog, padding=(30, 12, 30, 5))
        form_frame.pack(fill=tk.X)

        # 服务器地址 - 可编辑下拉框
        ttk.Label(form_frame, text="服务器地址:").pack(anchor=tk.W, pady=(0, 2))
        self.server_var = tk.StringVar()
        self.server_combo = ttk.Combobox(form_frame, textvariable=self.server_var, width=38)
        self.server_combo.pack(fill=tk.X, pady=(0, 8))

        # 用户名
        ttk.Label(form_frame, text="用户名:").pack(anchor=tk.W, pady=(0, 2))
        self.username_entry = ttk.Entry(form_frame, width=38)
        self.username_entry.pack(fill=tk.X, pady=(0, 8))

        # 密码
        ttk.Label(form_frame, text="密码:").pack(anchor=tk.W, pady=(0, 2))
        self.password_entry = ttk.Entry(form_frame, width=38, show="*")
        self.password_entry.pack(fill=tk.X, pady=(0, 14))

        # 回车键绑定
        self.password_entry.bind("<Return>", lambda e: self._do_login())
        self.username_entry.bind("<Return>", lambda e: self.password_entry.focus())
        self.server_combo.bind("<Return>", lambda e: self.username_entry.focus())

        # 按钮区域
        btn_frame = ttk.Frame(form_frame)
        btn_frame.pack(fill=tk.X, pady=(0, 5))

        self.login_btn = ttk.Button(btn_frame, text="登  录", command=self._do_login)
        self.login_btn.pack(fill=tk.X, ipady=4)

        skip_frame = ttk.Frame(form_frame)
        skip_frame.pack(fill=tk.X, pady=(5, 0))
        ttk.Button(skip_frame, text="跳过登录（仅使用本地连接）",
                   command=self._do_skip).pack(fill=tk.X)

        # 错误/状态提示
        self.error_var = tk.StringVar()
        self.error_label = ttk.Label(form_frame, textvariable=self.error_var,
                                     foreground="red", wraplength=340)
        self.error_label.pack(pady=(8, 0))

    def _fill_saved_data(self):
        """填充已保存的配置"""
        saved_server = self.config.get("server_url", "")
        saved_user = self.config.get("auth_username", "")
        saved_pass = self.config.get("auth_password", "")

        # 构建服务器地址下拉列表
        server_history = self.config.get("server_history", [])
        if saved_server and saved_server not in server_history:
            server_history.insert(0, saved_server)
        if server_history:
            self.server_combo["values"] = server_history

        # 填入当前值
        if saved_server:
            self.server_var.set(saved_server)
        if saved_user:
            self.username_entry.insert(0, saved_user)
        if saved_pass:
            self.password_entry.insert(0, saved_pass)

        # 有完整凭据时自动登录
        if saved_server and saved_user and saved_pass:
            self.dialog.after(200, self._do_login)

    def _do_login(self):
        """执行登录"""
        server_url = self.server_var.get().strip()
        username = self.username_entry.get().strip()
        password = self.password_entry.get()

        if not server_url:
            self.error_var.set("请输入服务器地址")
            return
        if not username:
            self.error_var.set("请输入用户名")
            return
        if not password:
            self.error_var.set("请输入密码")
            return

        self.error_var.set("正在登录...")
        self.login_btn.configure(state="disabled")
        self.dialog.update()

        # 更新 API 地址
        self.api.base_url = server_url.rstrip("/") + "/api"

        try:
            user_info = self.api.login(username, password)

            # 记录服务器地址历史
            history = self.config.get("server_history", [])
            if server_url not in history:
                history.insert(0, server_url)
                history = history[:10]  # 最多保留10条
                self.config["server_history"] = history

            self.result = {
                "server_url": server_url,
                "username": username,
                "password": password,
                "user": user_info,
            }
            logger.info(f"登录成功: {username} (role={user_info.get('role', '')})")
            self.dialog.destroy()
        except Exception as e:
            logger.warning(f"登录失败: {e}")
            self.error_var.set(str(e))
            self.login_btn.configure(state="normal")

    def _do_skip(self):
        """跳过登录，直接进入主界面"""
        logger.info("用户跳过登录，将仅使用本地连接")
        self.result = self.SKIP_LOGIN
        self.dialog.destroy()

    def _on_close(self):
        """窗口关闭时退出程序"""
        self.result = None
        self.dialog.destroy()

    def wait(self):
        """等待对话框关闭，返回登录结果、SKIP_LOGIN 或 None"""
        self.dialog.wait_window()
        return self.result
