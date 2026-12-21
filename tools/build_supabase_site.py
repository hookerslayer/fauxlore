"""Build the public static client without database dumps, sources or credentials."""
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUBLIC = (
    'index.html', 'viewer.js', 'viewer-core.js', 'viewer-gl-ui.js', 'viewer-labels-ui.js',
    'viewer-overlays-ui.js', 'viewer-draw-ui.js', 'viewer-military-ui.js', 'viewer-input-ui.js',
    'viewer-data-ui.js', 'viewer.css', 'viewer-base.css', 'viewer-shell.css', 'viewer-sections.css',
    'retro.css', 'retro-shell.css',
    'ui.js', 'ui-core.js', 'account-ui.js',
    'economy-ui.js', 'economy-config-ui.js',
    'trade-ui.js', 'trade-proposal-ui.js',
    'diplomacy-ui.js',
    'army-ui.js', 'army-formations-ui.js', 'army-exhaustion-ui.js', 'army-battles-ui.js',
    'army-siege-ui.js', 'army-marker-ui.js',
    'admin-ui.js', 'admin-map-ui.js', 'admin-modifiers-ui.js', 'admin-users-ui.js',
    'state-ui.js', 'state-dynasty-ui.js', 'state-panels-ui.js', 'state-modifiers-ui.js',
    'state-list-ui.js', 'state-province-names-ui.js',
    'map-ui.js', 'map-actions-ui.js',
    'wall.js', 'wall-editor.js', 'modifier-catalog.js', 'rules.js', 'docs/fauxlore.md',
    'military-ui.js', 'garrison-ui.js', 'neutral-forces-ui.js', 'admin-rollback-ui.js',
    'state-principles.js', 'map-tools.js', 'table-tools.js', 'supabase-api.js',
    'vps-preview-client.js', 'vps-client.js', 'vps-postgrest-client.js', 'projection-sync.js',
    'view-state.js', 'local-events.js', 'supabase-return.html', 'supabase-return.js', 'app-config.js',
)


def public_source(name):
    # The repository root is the legacy GitHub Pages redirect, not the app.
    return ROOT / ('vps/production-index.html' if name == 'index.html' else name)


def main():
    target = ROOT / '.local/supabase-site'
    target.mkdir(parents=True, exist_ok=True)
    obsolete_roads = (target / 'map-data/road-tiles').resolve()
    if target.resolve() not in obsolete_roads.parents:
        raise RuntimeError('Road cache target is outside the local build')
    if obsolete_roads.exists():
        shutil.rmtree(obsolete_roads)
    for obsolete in ('economy.js', 'estate-demography.js', 'road-worker.js', 'road-routing.js'):
        (target / obsolete).unlink(missing_ok=True)
    for obsolete in ('military-terrain.png', 'military-terrain-bounds.json'):
        (target / 'map-data' / obsolete).unlink(missing_ok=True)
    (target / 'docs' / 'rules.md').unlink(missing_ok=True)
    old_calculator = (target / 'sixiemeterre_northeast').resolve()
    if target.resolve() not in old_calculator.parents:
        raise RuntimeError('Old calculator target is outside the local build')
    if old_calculator.exists():
        shutil.rmtree(old_calculator)
    for name in PUBLIC:
        destination = target / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(public_source(name), destination)
    for name in ('assets', 'map-data/tiles'):
        shutil.copytree(ROOT / name, target / name, dirs_exist_ok=True)
    for name in ('province-adjacency.json',):
        shutil.copy2(ROOT / 'map-data' / name, target / 'map-data' / name)
    print(target)


if __name__ == '__main__':
    main()
