"""配置管理模块"""

import os
import sys
import json
import logging

logger = logging.getLogger("MstscClient")

# 应用目录
if getattr(sys, 'frozen', False):
    APP_DIR = os.path.dirname(sys.executable)
else:
    APP_DIR = os.path.dirname(os.path.abspath(__file__))

DEFAULT_SERVER = ""
CONFIG_FILE = os.path.join(APP_DIR, "client_config.json")
LOG_FILE = os.path.join(APP_DIR, "mstsc_client.log")


def load_config():
    """加载客户端配置"""
    default = {
        "server_url": DEFAULT_SERVER,
        "local_connections": [],
        "auth_username": "",
        "auth_password": "",
    }
    if os.path.exists(CONFIG_FILE):
        try:
            with open(CONFIG_FILE, "r", encoding="utf-8") as f:
                cfg = json.load(f)
            # 确保所有默认字段存在
            for k, v in default.items():
                if k not in cfg:
                    cfg[k] = v
            return cfg
        except Exception as e:
            logger.error(f"加载配置文件失败: {e}")
    return default


def save_config(cfg):
    """保存客户端配置"""
    with open(CONFIG_FILE, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2, ensure_ascii=False)


def next_local_id(cfg):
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
