"""Safety checks only: no providers, sockets, model loads or Swift workers."""
import unittest
import errno
from unittest.mock import patch
from pathlib import Path
from types import SimpleNamespace

import splash


class Safety(unittest.TestCase):
    def setUp(self):
        self.setting = dict(verification='auto', gpu=100, format='int8', stage='pilot')
        self.status = dict(verify_rows='auto', gpu_share=dict(percent=100),
            identity=dict(kv=dict(format='int8')), disk=dict(persistent=False, limit_bytes=1 << 30),
            memory_pressure='normal', thermal_state='nominal', memory_actual=dict(peak_bytes=20 << 30),
            metrics=dict(capacity_failures=0, metal_failures=0))

    def test_command_matches_managed_policy_with_nonpersistent_cache(self):
        args = SimpleNamespace(python=Path('/python'), core=Path('/core'),
                               model=Path('/model'), draft=Path('/draft'))
        for verification in ('auto', 'all'):
            for gpu in (90, 100):
                for fmt in ('int8', 'nvfp4'):
                    command = splash.launcher(args, dict(verification=verification, gpu=gpu, format=fmt), 49321)
                    for name, value in (('--port', '49321'), ('--verify-rows', verification),
                        ('--gpu-share', str(gpu)), ('--kv-format', fmt), ('--max-cache-disk', '1G'),
                        ('--state-format', 'bf16'), ('--cached-states', 'exact')):
                        self.assertEqual(command[command.index(name) + 1], value)
                    self.assertNotIn('--persistent-cache', command)
                    self.assertNotIn('--cache-dir', command)

    def test_pressure_and_live_cache_contract(self):
        splash.verify_status(self.status, self.setting)
        self.status['memory_pressure'] = 'warning'
        with self.assertRaises(RuntimeError):
            splash.verify_status(self.status, self.setting)
        splash.verify_status(self.status, self.setting, diagnostic=True)
        self.status['memory_pressure'] = 'critical'
        with self.assertRaises(RuntimeError):
            splash.verify_status(self.status, self.setting, diagnostic=True)
        self.status['memory_pressure'] = 'normal'
        self.status['disk']['persistent'] = True
        with self.assertRaises(RuntimeError):
            splash.verify_status(self.status, self.setting, diagnostic=True)

    def test_production_resident_and_unknown_listener_fail_closed(self):
        with patch.object(splash, 'host_check'), patch.object(splash, 'listening', return_value=True):
            for status in ({}, {'weights': {'released': False, 'restoring': False}},
                           {'weights': {'released': True, 'restoring': True}}):
                with patch.object(splash, 'get', return_value=status):
                    with self.assertRaises(RuntimeError):
                        splash.production_check()

    def test_production_released_but_active_is_rejected(self):
        status = dict(weights=dict(released=True, restoring=False), active_requests=[{'id': 'busy'}])
        with patch.object(splash, 'host_check'), patch.object(splash, 'listening', return_value=True), \
             patch.object(splash, 'get', return_value=status):
            with self.assertRaises(RuntimeError):
                splash.production_check()

    def test_diagnostic_rejects_resource_failures(self):
        for field in ('capacity_failures', 'metal_failures'):
            self.status['metrics'][field] = 1
            with self.assertRaises(RuntimeError):
                splash.verify_status(self.status, self.setting, diagnostic=True)
            self.status['metrics'][field] = 0

    def test_host_warning_needs_explicit_mode_and_critical_always_stops(self):
        with patch.object(splash.subprocess, 'check_output', return_value='4'):
            with self.assertRaises(RuntimeError):
                splash.host_check(True)
        with patch.object(splash.subprocess, 'check_output', return_value='2\n'):
            splash.host_check(True)
            with self.assertRaises(RuntimeError):
                splash.host_check()

    def test_network_permission_denial_is_not_an_absent_listener(self):
        with patch.object(splash.socket, 'socket') as socket:
            socket.return_value.__enter__.return_value.connect_ex.return_value = errno.EPERM
            with self.assertRaises(RuntimeError):
                splash.listening(8864)

    def test_scheduler_contract_rejects_unknown_blocks(self):
        self.assertEqual(splash.validate_setting(self.setting), self.setting)
        self.setting['stage'] = 'confirmation'
        splash.validate_setting(self.setting)
        self.setting['gpu'] = 50
        with self.assertRaises(RuntimeError):
            splash.validate_setting(self.setting)


if __name__ == '__main__':
    unittest.main()
