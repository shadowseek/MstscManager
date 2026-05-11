"""
远程连接管理器 - Python客户端
通过mstsc命令连接远程桌面，支持单屏/双屏/全屏模式
"""

import sys
import logging
import ctypes
import ctypes.wintypes

from config_manager import APP_DIR, LOG_FILE, load_config, save_config
from api_client import MstscAPI
from login_dialog import LoginDialog

# ============ 单实例控制 ============

MUTEX_NAME = "MstscManager_SingleInstance_Mutex"
WINDOW_TITLE = "远程连接管理器"


def _bring_existing_to_front():
    """查找已运行的窗口并将其激活到前台"""
    user32 = ctypes.windll.user32
    hwnd = user32.FindWindowW(None, WINDOW_TITLE)
    if hwnd:
        SW_RESTORE = 9
        if user32.IsIconic(hwnd):
            user32.ShowWindow(hwnd, SW_RESTORE)
        user32.SetForegroundWindow(hwnd)
        return True
    return False


def _acquire_single_instance():
    """尝试获取互斥量，如果已存在则激活已有窗口并返回 False"""
    kernel32 = ctypes.windll.kernel32
    mutex = kernel32.CreateMutexW(None, True, MUTEX_NAME)
    ERROR_ALREADY_EXISTS = 183
    if kernel32.GetLastError() == ERROR_ALREADY_EXISTS:
        kernel32.CloseHandle(mutex)
        _bring_existing_to_front()
        return False
    # 保持 mutex 引用防止被 GC 释放
    _acquire_single_instance._mutex = mutex
    return True

# ============ 日志配置 ============

logging.basicConfig(
    level=logging.DEBUG,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[
        logging.FileHandler(LOG_FILE, encoding="utf-8"),
        logging.StreamHandler(sys.stdout)
    ]
)
logger = logging.getLogger("MstscClient")


# ============ 主入口 ============

def main():
    import tkinter as tk

    # 单实例检查：如果已在运行，激活已有窗口后退出
    if not _acquire_single_instance():
        return

    logger.info("========== MstscManager 客户端启动 ==========")
    logger.info(f"日志文件: {LOG_FILE}")
    logger.info(f"工作目录: {APP_DIR}")
    logger.info(f"Python: {sys.version}")
    logger.info(f"Frozen: {getattr(sys, 'frozen', False)}")

    # 加载配置
    config = load_config()
    api = MstscAPI(
        config.get("server_url", ""),
        config.get("auth_username", ""),
        config.get("auth_password", ""),
    )

    # 创建隐藏的根窗口
    root = tk.Tk()
    root.withdraw()

    from app import MstscManagerApp

    # 首次判断是否需要显示登录
    show_login = bool(config.get("server_url", "").strip())

    while True:
        user_info = None

        if show_login:
            # 弹出登录对话框
            login = LoginDialog(root, api, config)
            result = login.wait()

            if result is None:
                # 用户关闭了登录窗口
                logger.info("用户取消登录，退出")
                break

            if result != LoginDialog.SKIP_LOGIN:
                # 登录成功，保存凭据
                config["server_url"] = result["server_url"]
                config["auth_username"] = result["username"]
                config["auth_password"] = result["password"]
                save_config(config)

                # 更新 API 凭据
                api.base_url = result["server_url"].rstrip("/") + "/api"
                api.set_credentials(result["username"], result["password"])
                user_info = result.get("user")
                logger.info(f"登录成功: {result['username']}")
            else:
                logger.info("用户跳过登录，仅使用本地连接")
        else:
            logger.info("配置中无服务器地址，跳过登录，仅使用本地连接")

        # 启动主界面
        root.deiconify()
        root.lift()
        root.attributes('-topmost', True)
        root.after(500, lambda: root.attributes('-topmost', False))
        root.focus_force()

        app = MstscManagerApp(root, config, api, user_info=user_info)
        app.run()

        if app.logout_requested:
            logger.info("用户退出到登录界面")
            # 清理界面
            for widget in root.winfo_children():
                widget.destroy()
            root.withdraw()
            # 清除凭据
            config["auth_username"] = ""
            config["auth_password"] = ""
            save_config(config)
            api.username = ""
            api.password = ""
            show_login = True  # 退出后总是显示登录
            continue
        else:
            break

    try:
        root.destroy()
    except Exception:
        pass


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        import traceback
        logger.error(f"程序异常退出: {e}\n{traceback.format_exc()}")
        try:
            import tkinter.messagebox
            tkinter.messagebox.showerror("错误", f"程序异常退出:\n{e}")
        except:
            pass
