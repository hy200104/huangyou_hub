"""
腾讯文档开放平台 · 在线智能表 API 最小客户端
零第三方依赖（只用标准库），便于在任意机器上快速验证。

已核对的接口：
  授权   GET  https://docs.qq.com/oauth/v2/app-account-token?client_id&client_secret
  刷新   GET  https://docs.qq.com/oauth/v2/token?client_id&client_secret&grant_type=refresh_token&refresh_token
  子表   GET  /openapi/smartbook/v2/files/{fileID}/sheets
  记录   POST /openapi/smartbook/v2/files/{fileID}/sheets/{sheetID}
         body: {"addRecords":{"records":[{"values":{...}}]}}
               {"getRecords":{"offset":0,"limit":5}}
               {"updateRecords":{"records":[{"recordID":"r1","values":{...}}]}}
               {"deleteRecords":{"recordIDs":["r1"]}}

字段值格式：
  文本   [{"type":"text","text":"内容"}]
  数字   123
  日期   "1640150219265"（毫秒时间戳字符串）
  勾选   true/false
"""

import json
import time
import urllib.error
import urllib.parse
import urllib.request

OAUTH = "https://docs.qq.com/oauth/v2"
OPENAPI = "https://docs.qq.com/openapi/smartbook/v2"


class TdocError(Exception):
    pass


class TdocClient:
    def __init__(self, client_id, client_secret, timeout=20):
        self.client_id = client_id
        self.client_secret = client_secret
        self.timeout = timeout
        self.access_token = None
        self.refresh_token = None
        self.expires_at = 0

    # ---------------- 授权 ----------------
    def fetch_app_account_token(self):
        """应用级账号 token：无需用户授权、无需 https 回调"""
        q = urllib.parse.urlencode({
            "client_id": self.client_id,
            "client_secret": self.client_secret,
        })
        data = self._get_json(f"{OAUTH}/app-account-token?{q}")
        self._store_token(data)
        return data

    def refresh(self):
        q = urllib.parse.urlencode({
            "client_id": self.client_id,
            "client_secret": self.client_secret,
            "grant_type": "refresh_token",
            "refresh_token": self.refresh_token,
        })
        data = self._get_json(f"{OAUTH}/token?{q}")
        self._store_token(data)
        return data

    def _store_token(self, data):
        self.access_token = data.get("access_token")
        self.refresh_token = data.get("refresh_token") or self.refresh_token
        self.expires_at = time.time() + int(data.get("expires_in") or 0)

    def ensure_token(self):
        if not self.access_token:
            self.fetch_app_account_token()
        elif self.expires_at and time.time() > self.expires_at - 300:
            self.refresh()

    # ---------------- 底层 HTTP ----------------
    def _get_json(self, url):
        req = urllib.request.Request(url, headers={"Accept": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as r:
                return json.loads(r.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            raise TdocError(f"HTTP {e.code}: {e.read().decode('utf-8', 'ignore')[:300]}")
        except urllib.error.URLError as e:
            raise TdocError(f"网络错误: {e}")

    def call(self, file_id, sheet_id, body):
        """所有记录级接口都是 POST 到同一个地址，靠 body 区分动作"""
        self.ensure_token()
        url = f"{OPENAPI}/files/{file_id}/sheets/{sheet_id}"
        raw = json.dumps(body, ensure_ascii=False).encode("utf-8")
        req = urllib.request.Request(url, data=raw, method="POST", headers={
            "Authorization": f"Bearer {self.access_token}",
            "Content-Type": "application/json",
            "Accept": "application/json",
        })
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as r:
                data = json.loads(r.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            raise TdocError(f"HTTP {e.code}: {e.read().decode('utf-8', 'ignore')[:300]}")
        except urllib.error.URLError as e:
            raise TdocError(f"网络错误: {e}")

        if data.get("ret") not in (0, None):
            raise TdocError(f"ret={data.get('ret')} msg={data.get('msg')}")
        return data.get("data") or {}

    # ---------------- 资源 ----------------
    def list_sheets(self, file_id):
        self.ensure_token()
        url = f"{OPENAPI}/files/{file_id}/sheets"
        req = urllib.request.Request(url, headers={
            "Authorization": f"Bearer {self.access_token}",
            "Accept": "application/json",
        })
        with urllib.request.urlopen(req, timeout=self.timeout) as r:
            return json.loads(r.read().decode("utf-8"))

    # ---------------- 记录 ----------------
    def add_records(self, file_id, sheet_id, rows):
        """rows: [ {字段名: 值}, ... ]  —— 支持一次多行，这是原子性的关键"""
        return self.call(file_id, sheet_id,
                         {"addRecords": {"records": [{"values": r} for r in rows]}})

    def get_records(self, file_id, sheet_id, offset=0, limit=100):
        return self.call(file_id, sheet_id,
                         {"getRecords": {"offset": offset, "limit": limit}})

    def update_records(self, file_id, sheet_id, rows):
        """rows: [ {"recordID": "r1", "values": {...}}, ... ]"""
        return self.call(file_id, sheet_id, {"updateRecords": {"records": rows}})

    def delete_records(self, file_id, sheet_id, record_ids):
        return self.call(file_id, sheet_id, {"deleteRecords": {"recordIDs": record_ids}})

    def get_all_records(self, file_id, sheet_id, page=200, max_pages=500):
        out, offset = [], 0
        for _ in range(max_pages):
            d = self.get_records(file_id, sheet_id, offset=offset, limit=page).get("getRecords", {})
            recs = d.get("records") or []
            out.extend(recs)
            if not d.get("hasMore"):
                break
            offset = d.get("next") or (offset + len(recs))
            if not recs:
                break
        return out


# ---------------- 字段值构造 ----------------
def text(v):
    return [{"type": "text", "text": str(v)}]


def number(v):
    return v


def date_ms(dt):
    return str(int(dt.timestamp() * 1000))


def read_text(values, field):
    v = values.get(field)
    if isinstance(v, list):
        return "".join(x.get("text", "") for x in v if isinstance(x, dict))
    return v
