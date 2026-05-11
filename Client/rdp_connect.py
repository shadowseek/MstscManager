"""远程桌面连接模块 - DPAPI密码加密和mstsc调用"""

import os
import subprocess
import tempfile
import logging
import ctypes
import ctypes.wintypes

logger = logging.getLogger("MstscClient")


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
    pwd_bytes = (password + "\0").encode("utf-16-le")

    blob_in = DATA_BLOB()
    blob_in.cbData = len(pwd_bytes)
    blob_in.pbData = ctypes.cast(
        ctypes.create_string_buffer(pwd_bytes, len(pwd_bytes)),
        ctypes.POINTER(ctypes.c_byte),
    )

    blob_out = DATA_BLOB()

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

    encrypted = bytes(
        ctypes.cast(blob_out.pbData, ctypes.POINTER(ctypes.c_byte * blob_out.cbData)).contents
    )

    ctypes.windll.kernel32.LocalFree(blob_out.pbData)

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
    logger.info(f"  [cmdkey回退] 添加凭据: exit={add_result.returncode}")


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

    # 修正域用户名格式：ND/User -> ND\User
    if "/" in username and "\\" not in username:
        old_username = username
        username = username.replace("/", "\\")
        logger.info(f"  用户名格式修正: {old_username} -> {username}")

    # 构造 full address
    if port == 3389 or port == "3389":
        full_address = ip
    else:
        full_address = f"{ip}:{port}"

    logger.info(f"  RDP地址: {full_address}")

    # 屏幕模式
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

    # 加密密码并嵌入 RDP 文件
    if password:
        encrypted_pwd = encrypt_rdp_password(password)
        if encrypted_pwd:
            rdp_content += f"password 51:b:{encrypted_pwd}\n"
            logger.info("  密码已嵌入RDP文件 (DPAPI加密)")
        else:
            logger.warning("  密码加密失败，将回退到 cmdkey 方式")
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

        try:
            retcode = proc.wait(timeout=3)
            if retcode != 0:
                logger.error(f"  mstsc异常退出: code={retcode}")
                raise Exception(f"mstsc退出码: {retcode}")
            else:
                logger.info(f"  mstsc正常退出: code=0")
        except subprocess.TimeoutExpired:
            logger.info(f"  mstsc正在连接中 (进程仍在运行)")

    except FileNotFoundError:
        logger.error("  ERROR: mstsc.exe 未找到！")
        raise Exception("找不到 mstsc.exe，请确认系统为 Windows")
    except Exception as e:
        logger.error(f"  启动mstsc异常: {e}")
        raise
