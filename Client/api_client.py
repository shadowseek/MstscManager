"""API客户端模块 - 与服务器通信（支持认证）"""

import logging
import requests

logger = logging.getLogger("MstscClient")


class MstscAPI:
    """与服务器通信的API客户端"""

    def __init__(self, server_url, username="", password=""):
        self.base_url = server_url.rstrip("/") + "/api"
        self.username = username
        self.password = password
        logger.info(f"API客户端初始化: {self.base_url}")

    def _auth(self):
        """返回 BasicAuth 元组"""
        if self.username and self.password:
            return (self.username, self.password)
        return None

    def set_credentials(self, username, password):
        """设置认证信息"""
        self.username = username
        self.password = password

    def login(self, username, password):
        """用户登录验证"""
        url = f"{self.base_url}/login"
        logger.info(f"POST {url} (user={username})")
        try:
            resp = requests.post(url, json={"username": username, "password": password}, timeout=10)
            data = resp.json()
            if data.get("code") == 0:
                self.username = username
                self.password = password
                logger.info(f"登录成功: {username}")
                return data.get("data")
            raise Exception(data.get("message", "登录失败"))
        except requests.exceptions.ConnectionError:
            raise Exception("无法连接到服务器，请检查地址是否正确")
        except requests.exceptions.Timeout:
            raise Exception("连接超时，请检查网络")
        except requests.exceptions.JSONDecodeError:
            raise Exception(f"服务器响应格式错误 (HTTP {resp.status_code})")

    def get_connections(self):
        """获取所有远程连接配置"""
        url = f"{self.base_url}/connections"
        logger.info(f"GET {url}")
        try:
            resp = requests.get(url, auth=self._auth(), timeout=10)
            data = resp.json()
            if data.get("code") == 0:
                conns = data.get("data", [])
                logger.info(f"获取到 {len(conns)} 个连接")
                return conns
            raise Exception(data.get("message", "获取列表失败"))
        except requests.exceptions.ConnectionError:
            logger.warning("无法连接服务器，使用本地数据")
            return []
        except requests.exceptions.Timeout:
            logger.warning("连接超时，使用本地数据")
            return []
        except requests.exceptions.JSONDecodeError:
            logger.warning(f"服务器响应格式错误 (HTTP {resp.status_code})")
            return []

    def get_connection(self, conn_id):
        """获取单个连接配置"""
        url = f"{self.base_url}/connections/{conn_id}"
        logger.info(f"GET {url}")
        resp = requests.get(url, auth=self._auth(), timeout=10)
        data = resp.json()
        if data.get("code") == 0:
            return data.get("data")
        raise Exception(data.get("message", "获取配置失败"))

    def get_groups(self):
        """获取组别列表（需要admin权限）"""
        url = f"{self.base_url}/groups"
        logger.info(f"GET {url}")
        try:
            resp = requests.get(url, auth=self._auth(), timeout=10)
            data = resp.json()
            if data.get("code") == 0:
                return data.get("data", [])
            return []
        except Exception:
            return []
