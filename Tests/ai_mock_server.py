#!/usr/bin/env python3
"""本地 mock OpenAI 兼容接口，用于 SmartSport AI 客户端离线测试。仅绑定 127.0.0.1。"""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

COUNTS = {}


def completion(content, finish="stop"):
    return {
        "id": "chatcmpl-test",
        "object": "chat.completion",
        "created": int(time.time()),
        "model": "mock-model",
        "choices": [
            {
                "index": 0,
                "message": {"role": "assistant", "content": content},
                "finish_reason": finish,
            }
        ],
        "usage": {"prompt_tokens": 10, "completion_tokens": 5, "total_tokens": 15},
    }


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _send(self, status, payload, content_type="application/json"):
        if isinstance(payload, (bytes, bytearray)):
            body = bytes(payload)
        elif isinstance(payload, (dict, list)):
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        else:
            body = str(payload).encode("utf-8")
        try:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_GET(self):
        if self.path == "/_health":
            self._send(200, {"ok": True, "counts": COUNTS})
        else:
            self._send(404, {"error": {"message": "not found"}})

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0") or 0)
        raw = self.rfile.read(length) if length else b""
        try:
            body = json.loads(raw.decode("utf-8"))
            if not isinstance(body, dict):
                body = {}
        except Exception:
            body = {}
        scenario = self.path.strip("/").split("/")[0]
        COUNTS[scenario] = COUNTS.get(scenario, 0) + 1
        auth = self.headers.get("Authorization", "")
        messages = body.get("messages", [])
        has_params = ("max_tokens" in body) or ("temperature" in body)

        if scenario == "ok":
            self._send(200, completion("OK"))
        elif scenario == "truncated":
            self._send(200, completion("这一版报告在句子中间就断了", "length"))
        elif scenario == "nested_ok":
            self._send(200, {"choices": [{"index": 0, "message": {"role": "assistant", "content": "nested ok"}}]})
        elif scenario == "echo":
            content = (
                f"auth={auth}|model={body.get('model')}|max_tokens={body.get('max_tokens')}"
                f"|temperature={body.get('temperature')}|stream={json.dumps(body.get('stream'))}"
                f"|messages={len(messages) if isinstance(messages, list) else 'x'}"
            )
            self._send(200, completion(content))
        elif scenario == "fallback":
            if has_params:
                self._send(
                    400,
                    {
                        "error": {
                            "message": "Unsupported parameter: 'max_tokens' is not supported with this model.",
                            "type": "invalid_request_error",
                        }
                    },
                )
            else:
                self._send(200, completion("fallback-ok|minimal-params"))
        elif scenario == "badrequest_other":
            self._send(400, {"error": {"message": "Invalid model id: fake-model"}})
        elif scenario == "slow":
            time.sleep(2.0)
            self._send(200, completion("slow-ok"))
        elif scenario == "badkey":
            self._send(401, {"error": {"message": "Incorrect API key provided", "code": "invalid_api_key"}})
        elif scenario == "nobalance":
            self._send(402, {"error": {"message": "Insufficient balance"}})
        elif scenario == "forbidden":
            self._send(403, {"error": {"message": "You do not have access to this model"}})
        elif scenario == "model404":
            self._send(404, {"error": {"message": "The model does not exist"}})
        elif scenario == "ratelimit":
            self._send(429, {"error": {"message": "Rate limit reached"}})
        elif scenario == "server500":
            self._send(500, {"error": {"message": "boom"}})
        elif scenario == "teapot":
            self._send(418, {"error": {"message": "teapot"}})
        elif scenario == "invalid":
            self._send(200, "this is not json", "text/plain")
        elif scenario == "invalid_choices":
            self._send(200, {"choices": []})
        elif scenario == "error_in_200":
            self._send(200, {"error": {"message": "quota exceeded"}})
        elif scenario == "empty":
            self._send(200, completion("   "))
        elif scenario == "sse":
            payload = b'data: {"choices":[{"delta":{"content":"x"}}]}\n\ndata: [DONE]\n\n'
            self._send(200, payload, "text/event-stream")
        else:
            self._send(404, {"error": {"message": "unknown scenario"}})


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 18765
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.daemon_threads = True
    print(f"mock server listening on {port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
