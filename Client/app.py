"""主应用界面模块"""

import os
import datetime
import webbrowser
import subprocess
import logging
import tkinter as tk
from tkinter import ttk, messagebox

import requests

from config_manager import save_config, next_local_id
from rdp_connect import connect_remote

logger = logging.getLogger("MstscClient")


class MstscManagerApp:
    """远程连接管理器GUI（带认证）"""

    def __init__(self, root, config, api, user_info=None):
        self.config = config
        self.api = api
        self.user_info = user_info
        self.is_local_mode = (user_info is None)
        self.logout_requested = False
        self.connections = []
        self.remote_connections = []
        self.all_groups = []
        self.group_map = {}  # {group_id: group_name}
        self._remote_widgets = []  # 远程相关控件(本地模式禁用)

        self.root = root
        self.root.title("远程连接管理器")
        self.root.geometry("960x650")
        self.root.minsize(800, 550)
        self.root.protocol("WM_DELETE_WINDOW", self._on_window_close)

        self.style = ttk.Style()
        self.style.theme_use("clam")

        self._build_ui()
        if not self.is_local_mode:
            self._load_groups()
        self._load_data()
        if self.is_local_mode:
            self._disable_remote_widgets()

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

        ttk.Label(toolbar, text="服务器:").pack(side=tk.LEFT)
        server_url = self.config.get("server_url", "")
        self.server_entry = ttk.Entry(toolbar, width=28)
        self.server_entry.insert(0, server_url if server_url and not self.is_local_mode else "(未连接)")
        self.server_entry.configure(state="readonly")
        self.server_entry.pack(side=tk.LEFT, padx=(4, 6))

        self.refresh_btn = ttk.Button(toolbar, text="刷新", command=self._load_data)
        self.refresh_btn.pack(side=tk.LEFT, padx=2)
        self._remote_widgets.append(self.refresh_btn)

        # 组别筛选
        ttk.Separator(toolbar, orient=tk.VERTICAL).pack(side=tk.LEFT, fill=tk.Y, padx=6)
        ttk.Label(toolbar, text="组别:").pack(side=tk.LEFT)
        self.group_var = tk.StringVar(value="全部组别")
        self.group_combo = ttk.Combobox(
            toolbar, textvariable=self.group_var, width=12, state="readonly",
            values=["全部组别"]
        )
        self.group_combo.pack(side=tk.LEFT, padx=4)
        self.group_combo.bind("<<ComboboxSelected>>", self._on_group_changed)
        self._remote_widgets.append(self.group_combo)

        # 屏幕模式选择
        ttk.Separator(toolbar, orient=tk.VERTICAL).pack(side=tk.LEFT, fill=tk.Y, padx=6)
        ttk.Label(toolbar, text="连接模式:").pack(side=tk.LEFT)
        self.screen_var = tk.StringVar(value="dual")
        screen_combo = ttk.Combobox(
            toolbar, textvariable=self.screen_var, width=10, state="readonly",
            values=["single", "dual", "fullscreen"]
        )
        screen_combo.pack(side=tk.LEFT, padx=4)

        # 用户信息
        if not self.is_local_mode:
            auth_user = self.config.get("auth_username", "")
            role = self.user_info.get("role", "") if self.user_info else ""
            role_labels = {"superadmin": "超管", "admin": "管理", "user": "用户"}
            role_text = role_labels.get(role, role)
            display = f"👤 {auth_user}" + (f" ({role_text})" if role_text else "")
            ttk.Label(toolbar, text=display, foreground="#1a73e8",
                      font=("Microsoft YaHei", 10)).pack(side=tk.RIGHT, padx=4)
        else:
            ttk.Label(toolbar, text="(离线模式)", foreground="gray",
                      font=("Microsoft YaHei", 9)).pack(side=tk.RIGHT, padx=4)

        # ---- 连接列表 ----
        list_frame = ttk.Frame(tab_conn, padding=(10, 0, 10, 10))
        list_frame.pack(fill=tk.BOTH, expand=True)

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

        # 日志颜色
        self.log_text.tag_configure("error", foreground="#f44747")
        self.log_text.tag_configure("warn", foreground="#cca700")
        self.log_text.tag_configure("info", foreground="#4fc1ff")
        self.log_text.tag_configure("success", foreground="#6a9955")

        # === Tab 2: 配置管理（打开Web页面） ===
        tab_config = ttk.Frame(self.notebook)
        self.notebook.add(tab_config, text=" 配置管理 ")
        self._config_page_opened = False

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
        self.open_config_btn = ttk.Button(btn_frame, text="\U0001f680 打开配置管理页面",
                   command=self._open_config_page)
        self.open_config_btn.pack(side=tk.LEFT, padx=5)
        self._remote_widgets.append(self.open_config_btn)

        self._config_status_var = tk.StringVar(
            value="请先登录服务器后使用此功能" if self.is_local_mode
            else "点击上方按钮或切换到此标签页时自动打开"
        )
        ttk.Label(center_frame, textvariable=self._config_status_var,
                  foreground="gray", font=("Microsoft YaHei", 9)).pack()

        # === Tab 3: 设置 ===
        self._build_settings_tab()

        # Tab 切换事件
        self.notebook.bind("<<NotebookTabChanged>>", self._on_tab_changed)

    # ============ 日志 ============

    def _log(self, message, level="info"):
        """在底部日志区显示消息"""
        timestamp = datetime.datetime.now().strftime("%H:%M:%S")
        self.log_text.configure(state=tk.NORMAL)
        self.log_text.insert(tk.END, f"[{timestamp}] {message}\n", level)
        self.log_text.see(tk.END)
        self.log_text.configure(state=tk.DISABLED)
        self.root.update()

    # ============ Tab 事件 ============

    def _on_tab_changed(self, event):
        """Tab 切换事件"""
        selected = self.notebook.index(self.notebook.select())
        if selected == 1 and not self.is_local_mode:
            server_url = self.config.get("server_url", "").rstrip("/") + "/"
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
        server_url = self.config.get("server_url", "").rstrip("/") + "/"
        self._config_url_var.set(server_url)
        logger.info(f"打开配置管理页面: {server_url}")

        edge_path = self._find_edge()
        try:
            if edge_path:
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

    # ============ 数据加载 ============

    def _load_data(self):
        """从服务器加载连接列表，并合并本地连接"""
        self.status_var.set("正在加载...")
        self.root.update()

        self.remote_connections = []
        server_url = self.config.get("server_url", "").strip()
        has_auth = bool(self.config.get("auth_username", "").strip())

        if server_url and has_auth and not self.is_local_mode:
            try:
                self.remote_connections = self.api.get_connections()
                self._log(f"成功加载 {len(self.remote_connections)} 个远程连接", "success")
            except requests.exceptions.ConnectionError:
                self._log("无法连接服务器: 连接被拒绝，请检查地址和端口", "error")
            except requests.exceptions.Timeout:
                self._log("连接服务器超时，请检查网络或服务器", "error")
            except Exception as e:
                self._log(f"远程加载失败: {e}", "error")
                logger.error(f"加载失败: {e}")
        elif self.is_local_mode:
            self._log("离线模式，仅显示本地连接", "info")
        elif not server_url:
            self._log("未配置服务器地址，仅显示本地连接", "info")
        else:
            self._log("未登录，仅显示本地连接", "info")

        # 标记来源
        for c in self.remote_connections:
            c["_source"] = "远程"

        self._apply_filter_and_render()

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

    # ============ 组别与筛选 ============

    def _load_groups(self):
        """加载组别列表"""
        self.all_groups = []
        self.group_map = {}
        if self.is_local_mode:
            return

        # 尝试从服务器获取（需要 admin 权限）
        try:
            groups = self.api.get_groups()
            if groups:
                self.all_groups = groups
        except Exception:
            pass

        # 回退到登录信息中的组别
        if not self.all_groups and self.user_info:
            self.all_groups = self.user_info.get("groups", [])

        # 构建映射并更新下拉框
        for g in self.all_groups:
            gid = g.get("id")
            gname = g.get("name", f"组{gid}")
            if gid is not None:
                self.group_map[gid] = gname

        values = ["全部组别"] + [self.group_map[gid] for gid in sorted(self.group_map.keys())]
        self.group_combo["values"] = values
        self.group_var.set("全部组别")

    def _get_selected_group_id(self):
        """获取当前选中的组别ID，返回 None 表示全部"""
        selected = self.group_var.get()
        if selected == "全部组别":
            return None
        for gid, gname in self.group_map.items():
            if gname == selected:
                return gid
        return None

    def _on_group_changed(self, event=None):
        """组别筛选变更"""
        self._apply_filter_and_render()

    def _apply_filter_and_render(self):
        """根据组别筛选并渲染列表"""
        filtered_remote = self.remote_connections
        selected_group_id = self._get_selected_group_id()
        if selected_group_id is not None:
            filtered_remote = [c for c in self.remote_connections
                               if c.get("group_id") == selected_group_id]

        local_conns = self.config.get("local_connections", [])
        for c in local_conns:
            c["_source"] = "本地"

        self.connections = filtered_remote + local_conns
        self._render_list()

        remote_cnt = len(filtered_remote)
        local_cnt = len(local_conns)
        total_remote = len(self.remote_connections)
        if selected_group_id is not None and total_remote != remote_cnt:
            self.status_var.set(f"远程 {remote_cnt}/{total_remote} 个 + 本地 {local_cnt} 个")
        else:
            self.status_var.set(f"远程 {remote_cnt} 个 + 本地 {local_cnt} 个")

    # ============ 远程控件管理 ============

    def _disable_remote_widgets(self):
        """本地模式下禁用远程相关控件"""
        for w in self._remote_widgets:
            try:
                w.configure(state="disabled")
            except Exception:
                pass

    # ============ 窗口事件 ============

    def _on_window_close(self):
        """窗口关闭"""
        self.logout_requested = False
        self.root.quit()

    def _do_logout(self):
        """退出到登录界面"""
        if not self.is_local_mode:
            if not messagebox.askyesno("确认", "确定要退出当前账号并返回登录界面吗？"):
                return
        self.logout_requested = True
        self.root.quit()

    # ============ 设置页面 ============

    def _build_settings_tab(self):
        """构建设置标签页"""
        tab_settings = ttk.Frame(self.notebook)
        self.notebook.add(tab_settings, text=" 设置 ")

        center = ttk.Frame(tab_settings)
        center.place(relx=0.5, rely=0.4, anchor="center")

        ttk.Label(center, text="⚙️ 设置",
                  font=("Microsoft YaHei", 18, "bold")).pack(pady=(0, 20))

        # 连接信息
        info_frame = ttk.LabelFrame(center, text="连接信息", padding=15)
        info_frame.pack(fill=tk.X, padx=20, pady=(0, 15))

        server_url = self.config.get("server_url", "") if not self.is_local_mode else "(未连接)"
        username = self.config.get("auth_username", "") if not self.is_local_mode else "(离线)"
        role = ""
        if self.user_info:
            role_map = {"superadmin": "超级管理员", "admin": "管理员", "user": "普通用户"}
            role = role_map.get(self.user_info.get("role", ""), self.user_info.get("role", ""))
        groups_text = "-"
        if self.user_info and self.user_info.get("groups"):
            gnames = [g.get("name", "") for g in self.user_info["groups"] if g.get("name")]
            groups_text = ", ".join(gnames) if gnames else "-"

        info_items = [
            ("服务器:", server_url or "(未配置)"),
            ("用户名:", username or "(未登录)"),
            ("角色:", role or "-"),
            ("所属组别:", groups_text),
        ]
        for i, (label, value) in enumerate(info_items):
            is_empty = value in ("(未连接)", "(离线)", "-", "(未配置)", "(未登录)")
            ttk.Label(info_frame, text=label, font=("Microsoft YaHei", 10)).grid(
                row=i, column=0, sticky="e", padx=(0, 10), pady=3)
            ttk.Label(info_frame, text=value, font=("Microsoft YaHei", 10),
                      foreground="gray" if is_empty else "#1a73e8").grid(
                row=i, column=1, sticky="w", pady=3)

        # 操作按钮
        btn_frame = ttk.Frame(center)
        btn_frame.pack(pady=(10, 0))
        logout_text = "🔄 退出到登录界面" if not self.is_local_mode else "🔑 登录服务器"
        ttk.Button(btn_frame, text=logout_text, command=self._do_logout).pack(
            fill=tk.X, ipady=4, padx=20)

    # ============ 连接操作 ============

    def _get_selected_connection(self):
        """获取当前选中的连接"""
        selection = self.tree.selection()
        if not selection:
            self._log("请先选择一个连接", "warn")
            return None

        item = self.tree.item(selection[0])
        vals = item["values"]
        source = vals[0]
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

        screen = self.screen_var.get() or conn.get("screen", "single")

        self.status_var.set(f"正在连接 {conn['ip']}...")
        self.root.update()

        try:
            logger.info(f"用户发起连接: name={conn.get('name','')}, ip={conn['ip']}, "
                        f"port={conn.get('port',3389)}, screen={screen}")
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
        """显示本地连接编辑对话框"""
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
        data["id"] = next_local_id(self.config)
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
