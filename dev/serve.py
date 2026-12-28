#!/usr/bin/env python3
"""
自定义指数看板 —— 静态服务 + 行情代理（单进程，端口 8765）

为什么需要代理层
----------------
1) CORS：新浪 (money.finance.sina.com.cn)、东方财富 (push2his.eastmoney.com)
   均不返回 Access-Control-Allow-Origin，浏览器直接跨域 fetch 必然失败
   （表现为 "Failed to fetch"）。只有腾讯 proxy.finance.qq.com 带 CORS 头，
   一旦它也被限流，整条链路就断。
2) WAF：腾讯 web.ifzq.gtimg.cn 对本机 IP 持续返回 501（已验证加 UA/Referer 无效），
   该接口不可用。

代理层把「跨域」变成「同源」，让前端可以放心在多个数据源之间回退。
只允许转发白名单域名，避免变成开放代理。

用法：python3 serve.py [端口]        默认 8765
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

# 静态根 = 项目根（本文件在 dev/ 下，index.html / presets.json / vendor 在上一级）
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765

# 只允许这些源，防止被当作开放代理滥用
ALLOWED_HOSTS = {
    'web.ifzq.gtimg.cn',
    'ifzq.gtimg.cn',
    'proxy.finance.qq.com',
    'qt.gtimg.cn',
    'sqt.gtimg.cn',
    'web.sqt.gtimg.cn',
    'money.finance.sina.com.cn',
    'quotes.sina.cn',
    'vip.stock.finance.sina.com.cn',
    'push2his.eastmoney.com',
    'push2.eastmoney.com',
}

UA = ('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36')


class Handler(__import__('http.server', fromlist=['SimpleHTTPRequestHandler']).SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=ROOT, **kw)

    # 静默默认的逐请求日志
    def log_message(self, fmt, *args):
        pass

    def _send(self, code, body=b'', ctype='application/json; charset=utf-8', extra=None):
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Cache-Control', 'no-store')
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(body)

    def do_OPTIONS(self):
        self._send(204, b'', 'text/plain')

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path == '/api/proxy':
            return self._proxy(parsed)
        if parsed.path == '/api/health':
            return self._send(200, json.dumps({'ok': True, 'port': PORT}).encode())
        return super().do_GET()

    def do_HEAD(self):
        return self.do_GET()

    def _proxy(self, parsed):
        q = urllib.parse.parse_qs(parsed.query)
        target = (q.get('url') or [''])[0]
        if not target:
            return self._send(400, b'{"error":"missing url"}')

        try:
            tp = urllib.parse.urlparse(target)
        except Exception:
            return self._send(400, b'{"error":"bad url"}')

        if tp.scheme != 'https' or tp.hostname not in ALLOWED_HOSTS:
            return self._send(403, json.dumps(
                {'error': 'host not allowed', 'host': tp.hostname}).encode())

        # charset=gbk 时把 GBK 字节转成 UTF-8，避免前端各自处理编码
        want_gbk = (q.get('charset') or [''])[0].lower() == 'gbk'

        req = urllib.request.Request(target, headers={
            'User-Agent': UA,
            'Referer': 'https://gu.qq.com/',
            'Accept': '*/*',
            'Accept-Language': 'zh-CN,zh;q=0.9',
        })
        try:
            with urllib.request.urlopen(req, timeout=15) as r:
                raw = r.read()
                ctype = r.headers.get('Content-Type', 'application/octet-stream')
                status = r.status
        except urllib.error.HTTPError as e:
            # 上游的 501/4xx 要原样传给前端，前端才能识别并切换到下一个源
            try:
                raw = e.read()
            except Exception:
                raw = b''
            ctype = e.headers.get('Content-Type', 'text/plain') if e.headers else 'text/plain'
            status = e.code
        except Exception as e:
            return self._send(502, json.dumps(
                {'error': 'upstream failed', 'detail': str(e)[:200]}).encode())

        if want_gbk:
            try:
                raw = raw.decode('gbk', 'ignore').encode('utf-8')
                ctype = 'text/plain; charset=utf-8'
            except Exception:
                pass

        return self._send(status, raw, ctype)


if __name__ == '__main__':
    print(f'自定义指数看板: http://127.0.0.1:{PORT}/index.html')
    print(f'代理接口: http://127.0.0.1:{PORT}/api/proxy?url=<encoded>')
    try:
        from http.server import ThreadingHTTPServer
        ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()
    except KeyboardInterrupt:
        pass
