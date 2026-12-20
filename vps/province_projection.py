"""Prepare an authorized province snapshot and run the isolated JS calculator."""

import json
import subprocess
import threading
import time

import psycopg
from psycopg.types.json import Jsonb

PROJECTION_SLOTS = threading.BoundedSemaphore(1)
WORKER = '/opt/fauxlore-projection/vps/province_worker.mjs'
MAX_SNAPSHOT_BYTES = 12_000_000
_SOURCE_LOCK = threading.Lock()
_INDICATOR_CACHE = {}
_INDICATOR_TTL = 600.0
_INDICATOR_LIMIT = 64
_FINANCE_CACHE = {}
_FINANCE_TTL = 600.0
_FINANCE_LIMIT = 64
_FINANCE_FORECAST_CACHE = {}
_FINANCE_FORECAST_TTL = 600.0
_FINANCE_FORECAST_LIMIT = 64
_TRADE_CACHE = {}
_TRADE_TTL = 600.0
_TRADE_LIMIT = 64
_PROVINCE_ECONOMY_CACHE = {}
_PROVINCE_ECONOMY_TTL = 600.0
_PROVINCE_ECONOMY_LIMIT = 64
_POLITICS_CACHE = {}
_POLITICS_TTL = 600.0
_POLITICS_LIMIT = 64
def cached_trade_summary(connection, state_id, rev_key):
    """Cache the SQL trade forecast summary per state and data revision."""
    key = (state_id, rev_key)
    now = time.monotonic()
    with _SOURCE_LOCK:
        entry = _TRADE_CACHE.get(key)
        if entry is not None and now - entry[0] < _TRADE_TTL:
            return entry[1]
    connection.execute('RESET ROLE')
    value = connection.execute(
        'SELECT public.state_trade_forecast_summary_api(%s)', (state_id,)).fetchone()[0]
    connection.execute('SET LOCAL ROLE authenticated')
    with _SOURCE_LOCK:
        _TRADE_CACHE[key] = (now, value)
        if len(_TRADE_CACHE) > _TRADE_LIMIT:
            _TRADE_CACHE.pop(next(iter(_TRADE_CACHE)))
    return value


def cached_tax_forecast(connection, prefix, state_id, rev_key):
    """Cache the tax forecast route required only by the finance view."""
    key = (state_id, prefix, rev_key)
    now = time.monotonic()
    with _SOURCE_LOCK:
        entry = _TRADE_CACHE.get(('tax', key))
        if entry is not None and now - entry[0] < _TRADE_TTL:
            return entry[1]
    value = _read(connection, f'{prefix}/states/{state_id}/tax-forecast')
    with _SOURCE_LOCK:
        _TRADE_CACHE[('tax', key)] = (now, value)
        if len(_TRADE_CACHE) > _TRADE_LIMIT:
            _TRADE_CACHE.pop(next(iter(_TRADE_CACHE)))
    return value


def cached_province_economy(connection, state_id, rev_key):
    """Cache the SQL province preview batch per state and data revision."""
    key = (state_id, rev_key)
    now = time.monotonic()
    with _SOURCE_LOCK:
        entry = _PROVINCE_ECONOMY_CACHE.get(key)
        if entry is not None and now - entry[0] < _PROVINCE_ECONOMY_TTL:
            return entry[1]
    connection.execute('RESET ROLE')
    value = connection.execute(
        'SELECT public.state_province_economy_api(%s)', (state_id,)).fetchone()[0]
    connection.execute('SET LOCAL ROLE authenticated')
    with _SOURCE_LOCK:
        _PROVINCE_ECONOMY_CACHE[key] = (now, value)
        if len(_PROVINCE_ECONOMY_CACHE) > _PROVINCE_ECONOMY_LIMIT:
            _PROVINCE_ECONOMY_CACHE.pop(next(iter(_PROVINCE_ECONOMY_CACHE)))
    return value


def cached_politics_projection(connection, state_id, rev_key):
    """Cache the SQL politics breakdown per state and data revision."""
    key = (state_id, rev_key)
    now = time.monotonic()
    with _SOURCE_LOCK:
        entry = _POLITICS_CACHE.get(key)
        if entry is not None and now - entry[0] < _POLITICS_TTL:
            return entry[1]
    connection.execute('RESET ROLE')
    value = connection.execute(
        'SELECT public.state_politics_projection_api(%s)', (state_id,)).fetchone()[0]
    connection.execute('SET LOCAL ROLE authenticated')
    with _SOURCE_LOCK:
        _POLITICS_CACHE[key] = (now, value)
        if len(_POLITICS_CACHE) > _POLITICS_LIMIT:
            _POLITICS_CACHE.pop(next(iter(_POLITICS_CACHE)))
    return value


def cached_finance_inputs(connection, state_id, prefix, rev_key):
    """Cache finance inputs per state and data revision for a short TTL."""
    key = (state_id, prefix, rev_key)
    now = time.monotonic()
    with _SOURCE_LOCK:
        entry = _FINANCE_CACHE.get(key)
        if entry is not None and now - entry[0] < _FINANCE_TTL:
            return entry[1]
    value = connection.execute('SELECT fauxlore_vps_preview.finance_inputs(%s)',
                               (state_id,)).fetchone()[0]
    with _SOURCE_LOCK:
        _FINANCE_CACHE[key] = (now, value)
        if len(_FINANCE_CACHE) > _FINANCE_LIMIT:
            _FINANCE_CACHE.pop(next(iter(_FINANCE_CACHE)))
    return value


def cached_finance_forecast(connection, state_id, prefix, rev_key,
                            tax_buckets, trade_summary, military, permanent_modifiers):
    """Cache the finance forecast per state and data revision for a short TTL."""
    key = (state_id, prefix, rev_key)
    now = time.monotonic()
    with _SOURCE_LOCK:
        entry = _FINANCE_FORECAST_CACHE.get(key)
        if entry is not None and now - entry[0] < _FINANCE_FORECAST_TTL:
            return entry[1]
    params = [state_id] + [Jsonb(value) if value is not None else None
                           for value in (tax_buckets, trade_summary, military, permanent_modifiers)]
    connection.execute('RESET ROLE')
    value = connection.execute(
        'SELECT public.state_finance_forecast_prepared_api(%s,%s,%s,%s,%s)', params).fetchone()[0]
    connection.execute('SET LOCAL ROLE authenticated')
    with _SOURCE_LOCK:
        _FINANCE_FORECAST_CACHE[key] = (now, value)
        if len(_FINANCE_FORECAST_CACHE) > _FINANCE_FORECAST_LIMIT:
            _FINANCE_FORECAST_CACHE.pop(next(iter(_FINANCE_FORECAST_CACHE)))
    return value


def cached_indicators(connection, path, state_id, rev_key):
    """Cache state indicators per state and data revision for a short TTL."""
    key = (state_id, path, rev_key)
    now = time.monotonic()
    with _SOURCE_LOCK:
        entry = _INDICATOR_CACHE.get(key)
        if entry is not None and now - entry[0] < _INDICATOR_TTL:
            return entry[1]
    value = connection.execute("SELECT public.fauxlore_api(%s, 'GET', %s, NULL)",
                               (path, Jsonb({}))).fetchone()[0]
    with _SOURCE_LOCK:
        _INDICATOR_CACHE[key] = (now, value)
        if len(_INDICATOR_CACHE) > _INDICATOR_LIMIT:
            _INDICATOR_CACHE.pop(next(iter(_INDICATOR_CACHE)))
    return value


def _read(connection, path):
    return connection.execute("SELECT public.fauxlore_api(%s, 'GET', %s, NULL)",
                              (path, Jsonb({}))).fetchone()[0]


def _attach_resource_slots(routes):
    map_data = routes.get('map') or {}
    slots = map_data.get('resource_slots') or {}
    if not slots:
        return
    for route in routes.values():
        if not isinstance(route, dict):
            continue
        for key in ('provinces', 'owned_provinces'):
            items = route.get(key)
            if not isinstance(items, list):
                continue
            for province in items:
                if isinstance(province, dict):
                    province['slots'] = slots.get(str(province.get('id'))) or []


def build_province_snapshot(connection, province_id: int):
    """Called only after the server has bound a verified session and DB role."""
    map_data = _read(connection, 'map')
    snapshot = {'province_id': province_id, 'routes': {'map': map_data}, 'local_events': []}
    province = next((p for p in map_data.get('provinces', []) if p.get('id') == province_id), None)
    if not province or province.get('kind') != 'land':
        return snapshot
    layers = province.get('layers') or {}
    owner = layers.get('states') or {}
    occupation = province.get('occupation')
    occupied = bool(occupation) and occupation != owner.get('name')
    rates = province.get('occupation_estate_tax_rates') if occupied else owner.get('estate_tax_rates')
    if rates is None:
        return snapshot

    controlled_name = occupation if occupied else owner.get('name')
    controller = next((category for category in map_data.get('categories', [])
                       if category.get('layer') == 'states'
                       and str(category.get('name', '')).casefold() == str(controlled_name or '').casefold()), None)
    if controller and isinstance(controller.get('id'), int):
        rev_key = (str(map_data.get('data_revision', '')), str(map_data.get('live_revision', '')))
        snapshot['routes']['projection/province-economy'] = cached_province_economy(
            connection, controller['id'], rev_key)
    return snapshot


def build_state_snapshot(connection, state_id: int, view: str):
    timings = {}
    phase_started = time.perf_counter()
    identity = _read(connection, 'auth/me')
    admin = (identity.get('user') or {}).get('role') == 'admin'
    prefix = 'admin' if admin else 'my'
    states_path = f'{prefix}/states'
    states = _read(connection, states_path)
    timings['auth_and_states_ms'] = round((time.perf_counter() - phase_started) * 1000)
    routes = {'auth/me': identity, states_path: states}
    # The worker independently checks membership before looking at private data.
    revision = connection.execute('select fauxlore.map_revision()').fetchone()[0] or {}
    rev_key = (str(revision.get('data_revision')), str(revision.get('live_revision')))
    if view not in ('trade', 'finance'):
        # State projections need only revisions; the full map is used only for a single province.
        routes['map'] = {'data_revision': revision.get('data_revision'),
                         'live_revision': revision.get('live_revision')}
    if any(item.get('id') == state_id for item in states):
        path = f'{prefix}/states/{state_id}/indicators'
        if view == 'finance':
            phase_started = time.perf_counter()
            routes[path] = cached_indicators(connection, path, state_id, rev_key)
            timings['indicators_ms'] = round((time.perf_counter() - phase_started) * 1000)
        if view == 'politics':
            path = f'{prefix}/states/{state_id}/politics'
            routes[path] = connection.execute('SELECT fauxlore_vps_preview.politics_snapshot(%s)',
                                              (state_id,)).fetchone()[0]
            politics_projection = cached_politics_projection(connection, state_id, rev_key)
            indicator_path = f'{prefix}/states/{state_id}/indicators'
            indicators = politics_projection.get('indicators')
            if indicators is None:
                indicators = cached_indicators(connection, indicator_path, state_id, rev_key)
            routes[indicator_path] = indicators
            with _SOURCE_LOCK:
                _INDICATOR_CACHE[(state_id, indicator_path, rev_key)] = (time.monotonic(), indicators)
                if len(_INDICATOR_CACHE) > _INDICATOR_LIMIT:
                    _INDICATOR_CACHE.pop(next(iter(_INDICATOR_CACHE)))
            routes['projection/politics'] = {
                key: value for key, value in politics_projection.items() if key != 'indicators'}
        if view == 'provinces':
            routes['projection/province-economy'] = cached_province_economy(
                connection, state_id, rev_key)
        if view in ('trade', 'finance'):
            phase_started = time.perf_counter()
            summary = cached_trade_summary(connection, state_id, rev_key)
            routes['projection/trade-summary'] = summary
            details = {'trade-overview': {'trade_forecast': summary}}
            if view == 'finance':
                tax_route = cached_tax_forecast(connection, prefix, state_id, rev_key)
                routes[f'{prefix}/states/{state_id}/tax-forecast'] = tax_route
                details['tax-forecast'] = tax_route
            timings['trade_details_ms'] = round((time.perf_counter() - phase_started) * 1000)
            phase_started = time.perf_counter()
            # Handler trade/finance needs only revisions; the full private map
            # is no longer used after moving calculations to SQL.
            source = {'data_revision': revision.get('data_revision'),
                      'live_revision': revision.get('live_revision')}
            timings['revision_ms'] = round((time.perf_counter() - phase_started) * 1000)
            finance_inputs = None
            if view == 'finance':
                phase_started = time.perf_counter()
                finance_inputs = cached_finance_inputs(connection, state_id, prefix, rev_key)
                timings['finance_inputs_ms'] = round((time.perf_counter() - phase_started) * 1000)
                phase_started = time.perf_counter()
                tax_route = details.get('tax-forecast') or {}
                trade_overview = details.get('trade-overview') or {}
                indicators = routes.get(f'{prefix}/states/{state_id}/indicators') or {}
                military_input = (finance_inputs.get('military') or {}).get('upkeep_breakdown')
                routes[f'{prefix}/states/{state_id}/finance-forecast'] = cached_finance_forecast(
                    connection, state_id, prefix, rev_key,
                    tax_route.get('buckets'),
                    trade_overview.get('trade_forecast'),
                    military_input,
                    indicators.get('permanent_modifiers'))
                timings['finance_forecast_ms'] = round((time.perf_counter() - phase_started) * 1000)
            snapshot = {'state_id': state_id, 'view': view, 'routes': routes,
                        'local_events': [], 'projection_source': source, 'finance_inputs': finance_inputs}
            snapshot['_timings'] = timings
            return snapshot
    snapshot = {'state_id': state_id, 'view': view, 'routes': routes, 'local_events': []}
    snapshot['_timings'] = timings
    return snapshot


def run_province_worker(snapshot):
    encoded = json.dumps(snapshot, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    if len(encoded) > MAX_SNAPSHOT_BYTES:
        raise RuntimeError('Projection snapshot exceeds the limit')
    try:
        process = subprocess.run(
            ['/usr/bin/node', WORKER], input=encoded, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, timeout=15, check=True,
            env={'PATH': '/usr/bin:/bin', 'LANG': 'C.UTF-8'},
        )
        result = json.loads(process.stdout)
        if (not isinstance(result, dict) or result.get('status') not in (200, 403, 404)
                or not isinstance(result.get('body'), dict)):
            raise ValueError('Invalid worker response')
        return result
    except (OSError, subprocess.SubprocessError, ValueError) as exc:
        raise RuntimeError('Province projection failed') from exc
