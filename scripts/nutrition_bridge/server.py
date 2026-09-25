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
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = os.environ.get('NUTRITION_BRIDGE_TOKEN', '')
# Two people share this app: allow two analyses at once, no queue or broker.
BUSY = threading.BoundedSemaphore(2)
DISABLED = ['shell_tool', 'unified_exec', 'apps', 'plugins', 'hooks',
            'browser_use', 'computer_use', 'multi_agent', 'multi_agent_v2',
            'image_generation', 'code_mode', 'code_mode_host', 'view_image',
            'memories', 'skill_search', 'goals']


def analyze(body):
    content = body['input'][0]['content']
    images = [c['image_url'] for c in content if c['type'] == 'input_image']
    texts = [c['text'] for c in content if c['type'] == 'input_text']
    data = None
    extension = None
    if images:
        if len(images) != 1:
            raise ValueError('one image required')
        match = re.fullmatch(r'data:image/(jpeg|png|webp);base64,([A-Za-z0-9+/]+=*)', images[0])
        if not match:
            raise ValueError('invalid image')
        data = base64.b64decode(match[2], validate=True)
        extension = match[1]
        if not data or len(data) > 5_000_000:
            raise ValueError('invalid size')
    elif not texts:
        raise ValueError('missing input')
    prompt = body['instructions']
    schema = body['text']['format']['schema']
    if not isinstance(prompt, str) or not all(isinstance(t, str) for t in texts) or not isinstance(schema, dict):
        raise ValueError('invalid request')
    prompt += '\nContext and user request:\n' + '\n'.join(texts)
    if len(prompt) > 180000:
        raise ValueError('invalid request size')
    with tempfile.TemporaryDirectory(prefix='nutrition-') as folder:
        root = Path(folder)
        photo = root / ('photo.' + extension) if data else None
        if photo:
            photo.write_bytes(data)
        (root / 'schema.json').write_text(json.dumps(schema))
        output = root / 'result.json'
        command = [os.environ.get('CODEX_BIN', '/root/.local/bin/codex'), 'exec',
                   '--ignore-user-config', '--ignore-rules', '--ephemeral',
                   '--skip-git-repo-check', '--sandbox', 'read-only',
                   '-c', 'approval_policy="never"', '-c', 'web_search="disabled"',
                   '-c', 'model_reasoning_effort="low"',
                   '-c', 'project_doc_max_bytes=0',
                   '--cd', folder,
                   '--output-schema', str(root / 'schema.json'),
                   '--output-last-message', str(output)]
        if photo:
            command += ['--image', str(photo)]
        else:
            command += ['--model', 'gpt-6-luna']
        for feature in DISABLED:
            command += ['--disable', feature]
        command += ['-']
        # Never forward the bridge secret or other service credentials to Codex.
        env = {k: v for k, v in os.environ.items()
               if k in ('HOME', 'PATH', 'LANG', 'TMPDIR')}
        # Codex 0.156 sometimes dies during thread startup (-32603) in under a
        # second; that attempt used no model time, so retry it a couple of times.
        for attempt in range(3):
            started = time.monotonic()
            done = subprocess.run(command, input=prompt, text=True, env=env,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                                  timeout=50 if photo else 110)
            if (not done.returncode or time.monotonic() - started > 5
                    or 'thread/start' not in done.stderr):
                break
            print('codex startup failed, retrying', flush=True)
            time.sleep(1)
        if done.returncode:
            # Only Codex's own error lines: never the prompt, photo or model output.
            errors = [l[:300] for l in done.stderr.splitlines()
                      if l.startswith(('ERROR', 'Error', 'error:'))]
            print('codex exit', done.returncode, errors[-3:], flush=True)
            raise subprocess.CalledProcessError(done.returncode, command[0])
        result = json.loads(output.read_text())
        if not isinstance(result, dict) or (photo and not isinstance(result.get('items'), list)) or (not photo and not isinstance(result.get('reply'), str)):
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
