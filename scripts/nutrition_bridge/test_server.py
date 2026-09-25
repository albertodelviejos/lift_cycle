import json
from pathlib import Path
import threading
import unittest
from unittest.mock import patch
from urllib.request import Request, urlopen
from urllib.error import HTTPError
import server


class BridgeTest(unittest.TestCase):
    def test_command_is_isolated_and_temp_files_removed(self):
        folders = []
        def run(command, **kwargs):
            folders.append(Path(command[command.index('--cd') + 1]))
            self.assertEqual(command[command.index('--sandbox') + 1], 'read-only')
            self.assertIn('--ignore-user-config', command)
            self.assertNotIn('NUTRITION_BRIDGE_TOKEN', kwargs['env'])
            self.assertLessEqual(kwargs['timeout'], 50)
            for flag in server.DISABLED:
                self.assertIn(flag, command)
            Path(command[command.index('--output-last-message') + 1]).write_text(
                '{"note":"test","items":[]}')
            return server.subprocess.CompletedProcess(command, 0, stderr='')
        body = {'instructions':'Analyze food', 'input':[{'content':[
            {'type':'input_image','image_url':'data:image/png;base64,YWJj'}]}],
            'text':{'format':{'schema':{'type':'object'}}}}
        with patch.object(server.subprocess, 'run', side_effect=run):
            self.assertEqual(server.analyze(body)['status'], 'completed')
        self.assertFalse(folders[0].exists())
        body['input'][0]['content'][0]['image_url']='https://private/image'
        with self.assertRaises(ValueError):
            server.analyze(body)

    def test_text_chat_includes_context_without_image(self):
        def run(command, **kwargs):
            self.assertNotIn('--image', command)
            self.assertIn('allergies: nuts', kwargs['input'])
            self.assertEqual(kwargs['timeout'], 110)
            Path(command[command.index('--output-last-message') + 1]).write_text(
                '{"reply":"Propuesta","recipes":[],"changes":[],"goal":null}')
            return server.subprocess.CompletedProcess(command, 0, stderr='')
        body = {'instructions':'Plan meals', 'input':[{'content':[
            {'type':'input_text','text':'allergies: nuts'}]}],
            'text':{'format':{'schema':{'type':'object'}}}}
        with patch.object(server.subprocess, 'run', side_effect=run):
            self.assertEqual(server.analyze(body)['status'], 'completed')

    def test_http_auth_limit_and_busy(self):
        http = server.ThreadingHTTPServer(('127.0.0.1', 0), server.Handler)
        threading.Thread(target=http.serve_forever, daemon=True).start()
        url = f'http://127.0.0.1:{http.server_port}/v1/responses'
        try:
            with patch.object(server, 'TOKEN', 'secret'), patch.object(server, 'analyze', return_value={'status':'completed'}) as analyze:
                for headers, expected in [({},401), ({'Authorization':'Bearer secret','Content-Length':'7000001'},413)]:
                    with self.assertRaises(HTTPError) as e:
                        urlopen(Request(url,data=b'{}',headers=headers))
                    self.assertEqual(e.exception.code,expected)
                analyze.assert_not_called()
                # Two analyses may run at once; the third is told to retry.
                server.BUSY.acquire()
                server.BUSY.acquire()
                try:
                    with self.assertRaises(HTTPError) as e:
                        urlopen(Request(url,data=b'{}',headers={'Authorization':'Bearer secret'}))
                    self.assertEqual(e.exception.code,429)
                finally:
                    server.BUSY.release()
                    server.BUSY.release()
                with urlopen(Request(url,data=b'{}',headers={'Authorization':'Bearer secret'})) as response:
                    self.assertEqual(response.status,200)
        finally:
            http.shutdown()
            http.server_close()

    def test_codex_startup_failure_is_retried(self):
        calls = []
        def run(command, **kwargs):
            calls.append(command)
            if len(calls) < 3:
                return server.subprocess.CompletedProcess(command, 1,
                    stderr='Error: thread/start: thread/start failed (code -32603)')
            Path(command[command.index('--output-last-message') + 1]).write_text(
                '{"reply":"ok","items":[]}')
            return server.subprocess.CompletedProcess(command, 0, stderr='')
        body = {'instructions':'Log food', 'input':[{'content':[
            {'type':'input_text','text':'una manzana'}]}],
            'text':{'format':{'schema':{'type':'object'}}}}
        with patch.object(server.subprocess, 'run', side_effect=run), \
                patch.object(server.time, 'sleep'):
            self.assertEqual(server.analyze(body)['status'], 'completed')
        self.assertEqual(len(calls), 3)

    def test_other_codex_failures_are_not_retried(self):
        calls = []
        def run(command, **kwargs):
            calls.append(command)
            return server.subprocess.CompletedProcess(command, 1, stderr='Error: usage limit reached')
        body = {'instructions':'Log food', 'input':[{'content':[
            {'type':'input_text','text':'una manzana'}]}],
            'text':{'format':{'schema':{'type':'object'}}}}
        with patch.object(server.subprocess, 'run', side_effect=run):
            with self.assertRaises(server.subprocess.CalledProcessError):
                server.analyze(body)
        self.assertEqual(len(calls), 1)

if __name__ == '__main__':
    unittest.main()
