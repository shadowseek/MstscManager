"""
远程连接管理器 - Python客户端
通过mstsc命令连接远程桌面，支持单屏/双屏/全屏模式
"""

import os
import sys
import json
import subprocess
import tempfile
import logging
import datetime
import ctypes
import ctypes.wintypes
import webbrowser
import requests
import tkinter as tk
from tkinter import ttk, messagebox

# ============ 日志配置 ============

# 日志文件放在exe/脚本同级目录
if getattr(sys, 'frozen', False):
    _app_dir = os.path.dirname(sys.executable)
else:
    _app_dir = os.path.dirname(os.path.abspath(__file__))

LOG_FILE = os.path.join(_app_dir, "mstsc_client.log")
logging.basicConfig(
    level=logging.DEBUG,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[
        logging.FileHandler(LOG_FILE, encoding="utf-8"),
        logging.StreamHandler(sys.stdout)
    ]
)
logger = logging.getLogger("MstscClient")

# ============ 配置 ============

DEFAULT_SERVER = "http://120.26.174.252:18080"
CONFIG_FILE = os.path.join(_app_dir, "client_config.json")


def load_config():
    """加载客户端配置"""
    if os.path.exists(CONFIG_FILE):
        with open(CONFIG_FILE, "r", encoding="utf-8") as f:
            cfg = json.load(f)
            if "local_connections" not in cfg:
                cfg["local_connections"] = []
            return cfg
    return {"server_url": DEFAULT_SERVER, "local_connections": []}


def save_config(cfg):
    """保存客户端配置"""
    with open(CONFIG_FILE, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2, ensure_ascii=False)


def _next_local_id(cfg):
    """生成下一个本地连接ID (L1, L2, ...)"""
    max_id = 0
    for c in cfg.get("local_connections", []):
        lid = str(c.get("id", ""))
        if lid.startswith("L"):
            try:
                max_id = max(max_id, int(lid[1:]))
            except ValueError:
                pass
    return f"L{max_id + 1}"


# ============ API客户端 ============

class MstscAPI:
    """与服务器通信的API客户端"""

    def __init__(self, server_url):
        self.base_url = server_url.rstrip("/") + "/api"
        logger.info(f"API客户端初始化: {self.base_url}")

    def get_connections(self):
        """获取所有远程连接配置"""
        url = f"{self.base_url}/connections"
        logger.info(f"GET {url}")
        resp = requests.get(url, timeout=10)
        logger.debug(f"响应状态: {resp.status_code}")
        data = resp.json()
        if data.get("code") == 0:
            conns = data.get("data", [])
            logger.info(f"获取到 {len(conns)} 个连接")
            return conns
        raise Exception(data.get("message", "获取列表失败"))

    def get_connection(self, conn_id):
        """获取单个连接配置"""
        url = f"{self.base_url}/connections/{conn_id}"
        logger.info(f"GET {url}")
        resp = requests.get(url, timeout=10)
        data = resp.json()
        if data.get("code") == 0:
            return data.get("data")
        raise Exception(data.get("message", "获取配置失败"))


# ============ Windows DPAPI 密码加密 ============

class DATA_BLOB(ctypes.Structure):
    _fields_ = [
        ("cbData", ctypes.wintypes.DWORD),
        ("pbData", ctypes.POINTER(ctypes.c_byte)),
    ]


def encrypt_rdp_password(password):
    """
    使用 Windows DPAPI (CryptProtectData) 加密密码，
    生成 RDP 文件可用的 password 51:b: 格式字符串。
    """
    # RDP 密码需要 UTF-16LE 编码（含终止符）
    pwd_bytes = (password + "\0").encode("utf-16-le")

    blob_in = DATA_BLOB()
    blob_in.cbData = len(pwd_bytes)
    blob_in.pbData = ctypes.cast(
        ctypes.create_string_buffer(pwd_bytes, len(pwd_bytes)),
        ctypes.POINTER(ctypes.c_byte),
    )

    blob_out = DATA_BLOB()

    # CryptProtectData
    result = ctypes.windll.crypt32.CryptProtectData(
        ctypes.byref(blob_in),   # pDataIn
        None,                     # szDataDescr
        None,                     # pOptionalEntropy
        None,                     # pvReserved
        None,                     # pPromptStruct
        0x01,                     # dwFlags = CRYPTPROTECT_UI_FORBIDDEN
        ctypes.byref(blob_out),   # pDataOut
    )

    if not result:
        error = ctypes.GetLastError()
        logger.error(f"  CryptProtectData 失败, error={error}")
        return None

    # 读出加密后的字节
    encrypted = bytes(
        ctypes.cast(blob_out.pbData, ctypes.POINTER(ctypes.c_byte * blob_out.cbData)).contents
    )

    # 释放内存
    ctypes.windll.kernel32.LocalFree(blob_out.pbData)

    # 转为十六进制字符串
    hex_str = encrypted.hex()
    logger.info(f"  密码加密成功 ({len(encrypted)} bytes)")
    return hex_str


def _save_credentials_cmdkey(full_address, username, password):
    """cmdkey 方式保存凭据（作为 DPAPI 失败时的回退）"""
    termsrv_addr = f"TERMSRV/{full_address}"
    logger.info(f"  [cmdkey回退] 凭据目标: {termsrv_addr}")

    subprocess.run(
        ["cmdkey", f"/delete:{termsrv_addr}"],
        capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    add_result = subprocess.run(
        ["cmdkey", f"/generic:{termsrv_addr}", f"/user:{username}", f"/pass:{password}"],
        capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    logger.info(f"  [cmdkey回退] 添加凭据: exit={add_result.returncode}, out={add_result.stdout.strip()}")


# ============ 远程桌面连接 ============

def connect_remote(ip, port=3389, username="", password="", screen="single"):
    """
    使用mstsc连接远程桌面
    screen: single(单屏), dual(双屏/多屏), fullscreen(全屏)
    """
    logger.info("=" * 50)
    logger.info("发起远程桌面连接")
    logger.info(f"  目标: {ip}:{port}")
    logger.info(f"  用户: {username}")
    logger.info(f"  密码: {'*' * len(password) if password else '(空)'}")
    logger.info(f"  模式: {screen}")

    # 修正域用户名格式：ND/User -> ND\User（RDP 要求反斜杠）
    if "/" in username and "\\" not in username:
        old_username = username
        username = username.replace("/", "\\")
        logger.info(f"  用户名格式修正: {old_username} -> {username}")

    # 构造 full address（默认端口3389时不加端口号，避免兼容问题）
    if port == 3389 or port == "3389":
        full_address = ip
    else:
        full_address = f"{ip}:{port}"

    logger.info(f"  RDP地址: {full_address}")

    # 创建.rdp文件内容
    if screen == "dual":
        screen_mode = 2
        use_multimon = 1
    elif screen == "fullscreen":
        screen_mode = 2
        use_multimon = 0
    else:  # single
        screen_mode = 1
        use_multimon = 0

    rdp_content = f"""full address:s:{full_address}
username:s:{username}
screen mode id:i:{screen_mode}
use multimon:i:{use_multimon}
desktopwidth:i:1920
desktopheight:i:1080
session bpp:i:32
authentication level:i:0
prompt for credentials:i:0
negotiate security layer:i:1
enablecredsspsupport:i:1
disable wallpaper:i:0
allow font smoothing:i:1
allow desktop composition:i:1
redirectclipboard:i:1
autoreconnection enabled:i:1
"""

    # 加密密码并嵌入 RDP 文件（DPAPI 加密，mstsc 直接读取，无需 cmdkey）
    if password:
        encrypted_pwd = encrypt_rdp_password(password)
        if encrypted_pwd:
            rdp_content += f"password 51:b:{encrypted_pwd}\n"
            logger.info("  密码已嵌入RDP文件 (DPAPI加密)")
        else:
            logger.warning("  密码加密失败，将回退到 cmdkey 方式")
            # 回退：使用cmdkey
            _save_credentials_cmdkey(full_address, username, password)
    else:
        logger.info("  无密码")

    # 写入临时RDP文件
    rdp_file = os.path.join(tempfile.gettempdir(), f"mstsc_{ip.replace('.', '_')}.rdp")
    with open(rdp_file, "w", encoding="utf-8") as f:
        f.write(rdp_content)
    logger.info(f"  RDP文件: {rdp_file}")
    logger.debug(f"  RDP内容:\n{rdp_content}")

    # 启动mstsc
    cmd = ["mstsc", rdp_file]
    logger.info(f"  启动命令: {' '.join(cmd)}")

    try:
        proc = subprocess.Popen(cmd)
        logger.info(f"  mstsc已启动, PID={proc.pid}")

        # 短暂等待检查是否立即退出（通常意味着参数错误）
        try:
            retcode = proc.wait(timeout=3)
            if retcode != 0:
                logger.error(f"  mstsc异常退出: code={retcode}")
                raise Exception(f"mstsc退出码: {retcode}")
            else:
                logger.info(f"  mstsc正常退出: code=0")
        except subprocess.TimeoutExpired:
            # 3秒内没退出说明正在正常连接中
            logger.info(f"  mstsc正在连接中 (进程仍在运行)")

    except FileNotFoundError:
        logger.error("  ERROR: mstsc.exe 未找到！")
        raise Exception("找不到 mstsc.exe，请确认系统为 Windows")
    except Exception as e:
        logger.error(f"  启动mstsc异常: {e}")
        raise


# ============ GUI界面 ============

class MstscManagerApp:
    """远程连接管理器GUI"""

    def __init__(self):
        self.config = load_config()
        self.api = MstscAPI(self.config.get("server_url", DEFAULT_SERVER))
        self.connections = []

        self.root = tk.Tk()
        self.root.title("远程连接管理器")
        self.root.geometry("960x650")
        self.root.minsize(800, 550)

        # 设置图标和样式
        self.style = ttk.Style()
        self.style.theme_use("clam")

        self._build_ui()
        self._load_data()

    def _build_ui(self):
        """构建界面"""
        # ---- Notebook 分页 ----
        self.notebook = ttk.Notebook(self.root)
        self.notebook.pack(fill=tk.BOTH, expand=True, padx=5, pady=5)

        # === Tab 1: 远程连接 ===
        tab_conn = ttk.Frame(self.notebook)
        self.notebook.add(tab_conn, text=" 远程连接 ")

        # ---- 顶部工具栏 ----
        toolbar = ttk.Frame(tab_conn, padding=10)
        toolbar.pack(fill=tk.X)

        ttk.Label(toolbar, text="服务器地址:").pack(side=tk.LEFT)
        self.server_entry = ttk.Entry(toolbar, width=35)
        self.server_entry.insert(0, self.config.get("server_url", DEFAULT_SERVER))
        self.server_entry.pack(side=tk.LEFT, padx=(4, 8))

        ttk.Button(toolbar, text="连接服务器", command=self._connect_server).pack(side=tk.LEFT, padx=2)
        ttk.Button(toolbar, text="刷新列表", command=self._load_data).pack(side=tk.LEFT, padx=2)

        # 屏幕模式选择
        ttk.Separator(toolbar, orient=tk.VERTICAL).pack(side=tk.LEFT, fill=tk.Y, padx=10)
        ttk.Label(toolbar, text="连接模式:").pack(side=tk.LEFT)
        self.screen_var = tk.StringVar(value="dual")
        screen_combo = ttk.Combobox(
            toolbar, textvariable=self.screen_var, width=10, state="readonly",
            values=["single", "dual", "fullscreen"]
        )
        screen_combo.pack(side=tk.LEFT, padx=4)

        # ---- 连接列表 ----
        list_frame = ttk.Frame(tab_conn, padding=(10, 0, 10, 10))
        list_frame.pack(fill=tk.BOTH, expand=True)

        # Treeview
        columns = ("source", "id", "name", "ip", "port", "username", "password", "screen", "remark")
        self.tree = ttk.Treeview(list_frame, columns=columns, show="headings", selectmode="browse")

        col_config = [
            ("source", "来源", 60),
            ("id", "ID", 40),
            ("name", "名称", 120),
            ("ip", "IP地址", 140),
            ("port", "端口", 50),
            ("username", "账号", 100),
            ("password", "密码", 100),
            ("screen", "屏幕模式", 80),
            ("remark", "备注", 130),
        ]

        for col_id, heading, width in col_config:
            self.tree.heading(col_id, text=heading)
            self.tree.column(col_id, width=width, minwidth=40)

        # 滚动条
        scrollbar = ttk.Scrollbar(list_frame, orient=tk.VERTICAL, command=self.tree.yview)
        self.tree.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side=tk.RIGHT, fill=tk.Y)
        self.tree.pack(fill=tk.BOTH, expand=True)

        # 双击连接
        self.tree.bind("<Double-1>", self._on_double_click)

        # ---- 底部按钮栏 ----
        bottom = ttk.Frame(tab_conn, padding=(10, 5, 10, 0))
        bottom.pack(fill=tk.X)

        ttk.Button(bottom, text="🖥️ 连接选中的远程桌面", command=self._connect_selected).pack(side=tk.LEFT, padx=4)

        ttk.Separator(bottom, orient=tk.VERTICAL).pack(side=tk.LEFT, fill=tk.Y, padx=8)
        ttk.Button(bottom, text="➕ 添加本地", command=self._add_local).pack(side=tk.LEFT, padx=2)
        ttk.Button(bottom, text="✏️ 编辑本地", command=self._edit_local).pack(side=tk.LEFT, padx=2)
        ttk.Button(bottom, text="🗑️ 删除本地", command=self._delete_local).pack(side=tk.LEFT, padx=2)

        self.status_var = tk.StringVar(value="就绪")
        ttk.Label(bottom, textvariable=self.status_var, foreground="gray").pack(side=tk.RIGHT)

        # ---- 底部日志区 ----
        log_frame = ttk.LabelFrame(tab_conn, text="日志", padding=5)
        log_frame.pack(fill=tk.X, padx=10, pady=(2, 8))

        self.log_text = tk.Text(log_frame, height=4, wrap=tk.WORD, font=("Consolas", 9),
                                bg="#1e1e1e", fg="#cccccc", insertbackground="white",
                                state=tk.DISABLED, relief=tk.FLAT)
        log_scrollbar = ttk.Scrollbar(log_frame, orient=tk.VERTICAL, command=self.log_text.yview)
        self.log_text.configure(yscrollcommand=log_scrollbar.set)
        log_scrollbar.pack(side=tk.RIGHT, fill=tk.Y)
        self.log_text.pack(fill=tk.X, expand=True)

        # 配置日志颜色标签
        self.log_text.tag_configure("error", foreground="#f44747")
        self.log_text.tag_configure("warn", foreground="#cca700")
        self.log_text.tag_configure("info", foreground="#4fc1ff")
        self.log_text.tag_configure("success", foreground="#6a9955")

        # === Tab 2: 配置管理（打开Web页面） ===
        tab_config = ttk.Frame(self.notebook)
        self.notebook.add(tab_config, text=" 配置管理 ")
        self._config_page_opened = False

        # 居中布局容器
        center_frame = ttk.Frame(tab_config)
        center_frame.place(relx=0.5, rely=0.4, anchor="center")

        ttk.Label(center_frame, text="\U0001f310 连接配置管理",
                  font=("Microsoft YaHei", 18, "bold")).pack(pady=(0, 10))
        ttk.Label(center_frame, text="通过 Web 页面管理远程连接配置（增删改查）",
                  font=("Microsoft YaHei", 11)).pack(pady=(0, 20))

        self._config_url_var = tk.StringVar()
        url_frame = ttk.Frame(center_frame)
        url_frame.pack(pady=(0, 15))
        ttk.Label(url_frame, text="管理页面:", font=("Microsoft YaHei", 10)).pack(side=tk.LEFT)
        ttk.Entry(url_frame, textvariable=self._config_url_var, width=40,
                  state="readonly", font=("Consolas", 10)).pack(side=tk.LEFT, padx=5)

        btn_frame = ttk.Frame(center_frame)
        btn_frame.pack(pady=(0, 15))
        ttk.Button(btn_frame, text="\U0001f680 打开配置管理页面",
                   command=self._open_config_page).pack(side=tk.LEFT, padx=5)

        self._config_status_var = tk.StringVar(value="点击上方按钮或切换到此标签页时自动打开")
        ttk.Label(center_frame, textvariable=self._config_status_var,
                  foreground="gray", font=("Microsoft YaHei", 9)).pack()

        # Tab 切换事件：首次切到配置管理时自动打开
        self.notebook.bind("<<NotebookTabChanged>>", self._on_tab_changed)

    def _log(self, message, level="info"):
        """在底部日志区显示消息"""
        timestamp = datetime.datetime.now().strftime("%H:%M:%S")
        self.log_text.configure(state=tk.NORMAL)
        self.log_text.insert(tk.END, f"[{timestamp}] {message}\n", level)
        self.log_text.see(tk.END)
        self.log_text.configure(state=tk.DISABLED)
        self.root.update()

    def _on_tab_changed(self, event):
        """Tab 切换事件：首次切到配置管理时自动打开 Web 页面"""
        selected = self.notebook.index(self.notebook.select())
        if selected == 1:
            # 更新 URL 显示
            server_url = self.config.get("server_url", DEFAULT_SERVER).rstrip("/") + "/"
            self._config_url_var.set(server_url)
            if not self._config_page_opened:
                self._open_config_page()

    def _find_edge(self):
        """查找 Microsoft Edge 可执行文件"""
        candidates = [
            os.path.join(os.environ.get("ProgramFiles(x86)", ""), "Microsoft", "Edge", "Application", "msedge.exe"),
            os.path.join(os.environ.get("ProgramFiles", ""), "Microsoft", "Edge", "Application", "msedge.exe"),
            os.path.join(os.environ.get("LocalAppData", ""), "Microsoft", "Edge", "Application", "msedge.exe"),
        ]
        for p in candidates:
            if p and os.path.exists(p):
                return p
        return None

    def _open_config_page(self):
        """用 Edge App 模式或默认浏览器打开配置管理页面"""
        server_url = self.config.get("server_url", DEFAULT_SERVER).rstrip("/") + "/"
        self._config_url_var.set(server_url)
        logger.info(f"打开配置管理页面: {server_url}")

        edge_path = self._find_edge()
        try:
            if edge_path:
                # Edge App 模式：无地址栏、无标签页，类似独立应用
                subprocess.Popen(
                    [edge_path, f"--app={server_url}", "--window-size=1024,700"],
                    creationflags=subprocess.CREATE_NO_WINDOW
                )
                self._config_status_var.set("✅ 配置管理页面已在 Edge 中打开（App 模式）")
                self._log("配置管理页面已在 Edge App 模式中打开", "success")
            else:
                webbrowser.open(server_url)
                self._config_status_var.set("✅ 配置管理页面已在默认浏览器中打开")
                self._log("配置管理页面已在默认浏览器中打开", "success")
            self._config_page_opened = True
        except Exception as e:
            logger.error(f"打开配置管理页面失败: {e}")
            self._log(f"打开配置管理页面失败: {e}", "error")
            self._config_status_var.set("❌ 打开失败，请手动访问上方地址")

    def _connect_server(self):
        """更新服务器地址并重新加载"""
        url = self.server_entry.get().strip()
        if not url:
            self._log("请输入服务器地址", "warn")
            return
        self.config["server_url"] = url
        save_config(self.config)
        self._log(f"服务器地址已保存: {url}", "success")
        self.api = MstscAPI(url)
        self._load_data()

    def _load_data(self):
        """从服务器加载连接列表，并合并本地连接"""
        self.status_var.set("正在加载...")
        self.root.update()

        self.remote_connections = []
        try:
            self.remote_connections = self.api.get_connections()
            self._log(f"成功加载 {len(self.remote_connections)} 个远程连接", "success")
        except requests.exceptions.ConnectionError as e:
            self._log("无法连接服务器: 连接被拒绝，请检查地址和端口是否正确", "error")
            logger.error(f"连接服务器失败: {e}")
        except requests.exceptions.Timeout:
            self._log("连接服务器超时，请检查网络或服务器是否运行", "error")
        except Exception as e:
            self._log(f"远程加载失败: {e}", "error")
            logger.error(f"加载失败: {e}")

        # 标记来源
        for c in self.remote_connections:
            c["_source"] = "远程"
        local_conns = self.config.get("local_connections", [])
        for c in local_conns:
            c["_source"] = "本地"

        self.connections = self.remote_connections + local_conns
        self._render_list()
        remote_cnt = len(self.remote_connections)
        local_cnt = len(local_conns)
        self.status_var.set(f"远程 {remote_cnt} 个 + 本地 {local_cnt} 个")

    def _render_list(self):
        """渲染连接列表"""
        for item in self.tree.get_children():
            self.tree.delete(item)

        for conn in self.connections:
            pwd_display = "••••••" if conn.get("password") else ""
            screen_labels = {"single": "单屏幕", "dual": "双屏幕", "fullscreen": "全屏"}
            screen_text = screen_labels.get(conn.get("screen", "single"), conn.get("screen", ""))
            source = conn.get("_source", "远程")

            self.tree.insert("", tk.END, values=(
                source,
                conn.get("id", ""),
                conn.get("name", ""),
                conn.get("ip", ""),
                conn.get("port", 3389),
                conn.get("username", ""),
                pwd_display,
                screen_text,
                conn.get("remark", ""),
            ))

    def _get_selected_connection(self):
        """获取当前选中的连接"""
        selection = self.tree.selection()
        if not selection:
            self._log("请先选择一个连接", "warn")
            return None

        item = self.tree.item(selection[0])
        vals = item["values"]
        source = vals[0]  # "远程" or "本地"
        conn_id = vals[1]

        for conn in self.connections:
            if conn.get("_source") == source and str(conn.get("id")) == str(conn_id):
                return conn
        return None

    def _connect_selected(self):
        """连接选中的远程桌面"""
        conn = self._get_selected_connection()
        if not conn:
            return

        # 使用工具栏选择的屏幕模式，如果选择了的话
        screen_override = self.screen_var.get()
        screen = screen_override if screen_override else conn.get("screen", "single")

        self.status_var.set(f"正在连接 {conn['ip']}...")
        self.root.update()

        try:
            logger.info(f"用户发起连接: name={conn.get('name','')}, ip={conn['ip']}, port={conn.get('port',3389)}, screen={screen}")
            connect_remote(
                ip=conn["ip"],
                port=conn.get("port", 3389),
                username=conn.get("username", ""),
                password=conn.get("password", ""),
                screen=screen
            )
            self.status_var.set(f"已发起连接到 {conn['ip']}")
            self._log(f"已发起远程桌面连接: {conn.get('name','')} ({conn['ip']})", "success")
        except Exception as e:
            logger.error(f"连接失败: {e}", exc_info=True)
            self._log(f"连接失败: {e}", "error")
            self.status_var.set("连接失败")

    def _on_double_click(self, event):
        """双击连接"""
        self._connect_selected()

    # ============ 本地连接管理 ============

    def _show_local_dialog(self, title="添加本地连接", conn=None):
        """显示本地连接编辑对话框，返回填写的连接数据或None"""
        dlg = tk.Toplevel(self.root)
        dlg.title(title)
        dlg.geometry("420x360")
        dlg.resizable(False, False)
        dlg.transient(self.root)
        dlg.grab_set()

        result = {"ok": False, "data": {}}

        fields = [
            ("name", "名称", ""),
            ("ip", "IP地址", ""),
            ("port", "端口", "3389"),
            ("username", "账号", ""),
            ("password", "密码", ""),
            ("screen", "屏幕模式", "dual"),
            ("remark", "备注", ""),
        ]

        entries = {}
        for i, (key, label, default) in enumerate(fields):
            ttk.Label(dlg, text=f"{label}:").grid(row=i, column=0, padx=10, pady=6, sticky="e")
            if key == "screen":
                var = tk.StringVar(value=conn.get(key, default) if conn else default)
                combo = ttk.Combobox(dlg, textvariable=var, width=28, state="readonly",
                                     values=["single", "dual", "fullscreen"])
                combo.grid(row=i, column=1, padx=10, pady=6, sticky="w")
                entries[key] = var
            elif key == "password":
                ent = ttk.Entry(dlg, width=30, show="*")
                ent.insert(0, conn.get(key, default) if conn else default)
                ent.grid(row=i, column=1, padx=10, pady=6, sticky="w")
                entries[key] = ent
            else:
                ent = ttk.Entry(dlg, width=30)
                ent.insert(0, conn.get(key, default) if conn else default)
                ent.grid(row=i, column=1, padx=10, pady=6, sticky="w")
                entries[key] = ent

        def on_ok():
            data = {}
            for key, label, default in fields:
                if key == "screen":
                    data[key] = entries[key].get()
                else:
                    data[key] = entries[key].get().strip()
            if not data["ip"]:
                messagebox.showwarning("提示", "IP地址不能为空", parent=dlg)
                return
            try:
                data["port"] = int(data["port"]) if data["port"] else 3389
            except ValueError:
                data["port"] = 3389
            result["ok"] = True
            result["data"] = data
            dlg.destroy()

        btn_frame = ttk.Frame(dlg)
        btn_frame.grid(row=len(fields), column=0, columnspan=2, pady=15)
        ttk.Button(btn_frame, text="确定", command=on_ok).pack(side=tk.LEFT, padx=10)
        ttk.Button(btn_frame, text="取消", command=dlg.destroy).pack(side=tk.LEFT, padx=10)

        dlg.wait_window()
        return result["data"] if result["ok"] else None

    def _add_local(self):
        """添加本地连接"""
        data = self._show_local_dialog("添加本地连接")
        if not data:
            return
        data["id"] = _next_local_id(self.config)
        self.config.setdefault("local_connections", []).append(data)
        save_config(self.config)
        self._log(f"已添加本地连接: {data.get('name','')} ({data['ip']})", "success")
        self._load_data()

    def _edit_local(self):
        """编辑选中的本地连接"""
        conn = self._get_selected_connection()
        if not conn:
            return
        if conn.get("_source") != "本地":
            self._log("只能编辑本地连接，远程连接请到配置管理页面修改", "warn")
            return
        data = self._show_local_dialog("编辑本地连接", conn)
        if not data:
            return
        # 更新对应的本地连接
        for c in self.config.get("local_connections", []):
            if str(c.get("id")) == str(conn.get("id")):
                c.update(data)
                break
        save_config(self.config)
        self._log(f"已更新本地连接: {data.get('name','')} ({data['ip']})", "success")
        self._load_data()

    def _delete_local(self):
        """删除选中的本地连接"""
        conn = self._get_selected_connection()
        if not conn:
            return
        if conn.get("_source") != "本地":
            self._log("只能删除本地连接，远程连接请到配置管理页面修改", "warn")
            return
        name = conn.get("name", conn.get("ip", ""))
        if not messagebox.askyesno("确认删除", f"确定要删除本地连接 \"{name}\" 吗？"):
            return
        self.config["local_connections"] = [
            c for c in self.config.get("local_connections", [])
            if str(c.get("id")) != str(conn.get("id"))
        ]
        save_config(self.config)
        self._log(f"已删除本地连接: {name}", "success")
        self._load_data()

    def run(self):
        """启动应用"""
        self.root.mainloop()


# ============ 主入口 ============

def main():
    logger.info("========== MstscManager 客户端启动 ==========")
    logger.info(f"日志文件: {LOG_FILE}")
    logger.info(f"工作目录: {_app_dir}")
    logger.info(f"Python: {sys.version}")
    logger.info(f"Frozen: {getattr(sys, 'frozen', False)}")
    app = MstscManagerApp()
    app.run()


if __name__ == "__main__":
    main()
