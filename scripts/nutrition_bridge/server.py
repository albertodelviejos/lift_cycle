"""Private Responses-shaped adapter for the saved Codex ChatGPT login."""
import base64
import hmac
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = os.environ.get('NUTRITION_BRIDGE_TOKEN', '')
# ponytail: one scan at a time for this personal app; no queue or broker.
BUSY = threading.Lock()
DISABLED = ['shell_tool', 'unified_exec', 'apps', 'plugins', 'hooks',
            'browser_use', 'computer_use', 'multi_agent', 'multi_agent_v2',
            'image_generation', 'code_mode', 'code_mode_host', 'view_image',
            'memories', 'skill_search', 'goals']


def analyze(body):
    content = body['input'][0]['content']
    image = next(c['image_url'] for c in content if c['type'] == 'input_image')
    match = re.fullmatch(r'data:image/(jpeg|png|webp);base64,([A-Za-z0-9+/]+=*)', image)
    if not match:
        raise ValueError('invalid image')
    data = base64.b64decode(match[2], validate=True)
    if not data or len(data) > 5_000_000:
        raise ValueError('invalid size')
    prompt = body['instructions']
    schema = body['text']['format']['schema']
    if not isinstance(prompt, str) or len(prompt) > 10000 or not isinstance(schema, dict):
        raise ValueError('invalid request')
    with tempfile.TemporaryDirectory(prefix='nutrition-') as folder:
        root = Path(folder)
        photo = root / ('photo.' + match[1])
        photo.write_bytes(data)
        (root / 'schema.json').write_text(json.dumps(schema))
        output = root / 'result.json'
        command = [os.environ.get('CODEX_BIN', '/root/.local/bin/codex'), 'exec',
                   '--ignore-user-config', '--ignore-rules', '--ephemeral',
                   '--skip-git-repo-check', '--sandbox', 'read-only',
                   '-c', 'approval_policy="never"', '-c', 'web_search="disabled"',
                   '-c', 'model_reasoning_effort="low"',
                   '-c', 'project_doc_max_bytes=0',
                   '--cd', folder, '--image', str(photo),
                   '--output-schema', str(root / 'schema.json'),
                   '--output-last-message', str(output)]
        for feature in DISABLED:
            command += ['--disable', feature]
        command += ['-']
        # Never forward the bridge secret or other service credentials to Codex.
        env = {k: v for k, v in os.environ.items()
               if k in ('HOME', 'PATH', 'LANG', 'TMPDIR')}
        subprocess.run(command, input=prompt, text=True, env=env,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=50, check=True)
        result = json.loads(output.read_text())
        if not isinstance(result, dict) or not isinstance(result.get('items'), list):
            raise ValueError('invalid result')
        return {'status': 'completed', 'output': [{'content': [
            {'type': 'output_text', 'text': json.dumps(result)}]}]}


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(15)

    def log_message(self, *_):
        pass  # No photos, prompts, credentials or inference output in logs.

    def reply(self, code, body):
        print('response', code, 'length', self.headers.get('Content-Length', '-'),
              'chunked', self.headers.get('Transfer-Encoding') == 'chunked', flush=True)
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Connection', 'close')
        self.end_headers()
        self.wfile.write(data)
        self.close_connection = True

    def do_POST(self):
        if not TOKEN or not hmac.compare_digest(
                self.headers.get('Authorization', ''), 'Bearer ' + TOKEN):
            return self.reply(401, {'error': 'Unauthorized'})
        if self.path != '/v1/responses':
            return self.reply(404, {'error': 'Not found'})
        if not BUSY.acquire(blocking=False):
            return self.reply(429, {'error': 'Busy; retry later'})
        try:
            size = int(self.headers.get('Content-Length', '0'))
            if self.headers.get('Transfer-Encoding') or not 0 < size <= 7_000_000:
                return self.reply(413, {'error': 'Invalid body size'})
            raw = self.rfile.read(size)
            if len(raw) != size:
                raise ValueError('incomplete body')
            self.reply(200, analyze(json.loads(raw)))
        except (ValueError, KeyError, TypeError, IndexError, StopIteration):
            self.reply(400, {'error': 'Invalid request or result'})
        except subprocess.TimeoutExpired:
            self.reply(504, {'error': 'Analysis timed out'})
        except Exception:
            self.reply(502, {'error': 'Analysis unavailable'})
        finally:
            BUSY.release()


if __name__ == '__main__':
    if len(TOKEN) < 32:
        raise SystemExit('NUTRITION_BRIDGE_TOKEN must contain at least 32 characters')
    ThreadingHTTPServer(('127.0.0.1', 8787), Handler).serve_forever()
