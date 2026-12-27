"""Run synthetic tests only, without a game installation."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
from adapter_clients import run_adapter_tests
from registration_ui import run_ui_tests
from native_travel import run_travel_tests
from performance import run as run_performance_tests
from save_rehearsal import run as run_save_rehearsal

here = Path(__file__).resolve().parent

# Exercise schema migration without the WoW mocks or any player's saved data.
storage = LuaRuntime()
database = storage.execute((here.parent / 'src/Core/Database.lua').read_text(encoding="utf-8"))
storage.execute((here / 'database.lua').read_text(encoding="utf-8"), database)
print('DATABASE MIGRATION AND REGISTRATION STORAGE PASS')
storage.execute((here / 'migration_backup.lua').read_text(encoding="utf-8"), database)
print('MIGRATION BACKUP AND RECOVERY PASS')

protocol = storage.execute((here.parent / 'src/Core/Protocol.lua').read_text(encoding="utf-8"), database)
storage.execute((here / 'registration.lua').read_text(encoding="utf-8"), database, protocol)
print('TWO-CLIENT REGISTRATION PROTOCOL PASS')

session = storage.execute((here.parent / 'src/Core/Session.lua').read_text(encoding="utf-8"))
storage.execute((here / 'session.lua').read_text(encoding="utf-8"), session)
print('SESSION ALLOCATION AND RECOVERY PASS')
adapter = storage.execute((here.parent / 'src/Core/Adapter.lua').read_bytes(), protocol, session, database)
identity = storage.execute((here.parent / 'src/Core/Identity.lua').read_bytes(), database, adapter)
storage.execute((here / 'identity.lua').read_bytes(), database, identity)
print('ISOLATED IDENTITY AND ROUTING PASS')
run_adapter_tests()
print('TWO-CLIENT WOW ADAPTER PASS')
run_ui_tests()
print('REGISTRATION UI PASS')
run_travel_tests()
print("LEYLINER TRAVEL AND INTERFACE PASS")
run_save_rehearsal()
run_performance_tests()
print("OFFLINE PERFORMANCE BUDGETS AND TRAVEL GUARDS PASS")
