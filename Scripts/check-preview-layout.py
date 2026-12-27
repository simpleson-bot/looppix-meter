#!/usr/bin/env python3
"""Validate the bounds of actual native renders, rather than source constants."""
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
metrics = json.loads((root / 'render-metrics.json').read_text(encoding='utf-8'))
for theme in ['light', 'dark']:
    names = [theme+'-font-'+size for size in ['small','standard','large','extraLarge']]
    bounds = [metrics[name] for name in names]
    assert all(bound == bounds[0] for bound in bounds), (theme, bounds)
    assert bounds[0]['width'] == 340, (theme, bounds)
    print(theme, 'all four font sizes:', bounds[0])
    tasks = [metrics[theme+'-tasks-font-'+size] for size in ['small', 'standard', 'large', 'extraLarge']]
    assert tasks[0]['width'] == 340 and all(item == tasks[0] for item in tasks), (theme, tasks)
    assert metrics[theme+'-summary-tasks-full'] == metrics[theme+'-summary-full'], 'single task leaves an empty row'
    print(theme, 'task titles at all four font sizes:', tasks[0])
    controlNames = [theme+'-controls-'+size for size in ['small','standard','large','extraLarge']]
    if all(name in metrics for name in controlNames):
        controls = [metrics[name] for name in controlNames]
        assert all(bound == controls[0] for bound in controls), (theme, controls)
        print(theme, 'all control font sizes:', controls[0])
purity = ['aPlus', 'a', 'b', 'c', 'd', 'f', 'unknown', 'idle', 'city', 'long-city', 'mismatch', 'unsupported',
          'needs-key', 'checking', 'partial', 'silent', 'previous', 'offline']
sizes = ['small', 'standard', 'large', 'extraLarge']
for theme in ['light', 'dark']:
    pages = [theme+'-purity-'+name for name in purity + ['font-'+size for size in sizes]]
    low = [theme+'-purity-low-'+size for size in sizes]
    settings = [theme+'-tool-settings-'+size for size in sizes]
    for name in pages + low + settings:
        assert name in metrics and (root / (name+'.png')).stat().st_size > 0, 'missing preview: '+name
    for name in pages + low:
        assert metrics[name]['width'] == 340, (name, metrics[name])
    # The low screen really limits the page, and the same page is taller without the limit.
    for size in sizes:
        assert metrics[theme+'-purity-low-'+size]['height'] <= 420.5 < metrics[theme+'-purity-font-'+size]['height'], (theme, size)
    assert all(metrics[name] == {'width': 420, 'height': 620} for name in settings), (theme, [metrics[name] for name in settings])
    print(theme, 'purity pages:', len(pages), 'low-screen pages:', len(low), 'settings pages:', len(settings))
scenes = ['available', 'long', 'later', 'current', 'failed', 'checking', 'cancelled', 'disabled']
for theme in ['light', 'dark']:
    # The dot next to the settings menu must not move anything: same bounds as the same panel without it.
    for tool in ['codex', 'antigravity']:
        for size in ['standard', 'extraLarge']:
            dotted, plain = theme+'-update-panel-'+tool+'-'+size, theme+'-tools-'+tool+'-'+size
            assert metrics[dotted] == metrics[plain], (dotted, metrics[dotted], metrics[plain])
            assert (root / (dotted+'.png')).read_bytes() != (root / (plain+'.png')).read_bytes(), 'no dot drawn: '+dotted
    pages = {name: metrics[theme+'-update-'+name] for name in scenes + [name+'-extraLarge' for name in ['available', 'long', 'failed']]}
    for name, bound in pages.items():
        assert (root / (theme+'-update-'+name+'.png')).stat().st_size > 0, 'missing preview: '+name
        # Drawn at full length, so the group at the bottom is never cut off by scrolling.
        assert bound['width'] == 420, (theme, name, bound)
    height = {name: bound['height'] for name, bound in pages.items()}
    assert height['current'] < height['later'] < height['available'] < height['long'], (theme, height)
    assert height['current'] < height['failed'], (theme, height)
    # Long notes scroll inside their own box of at most 150 points.
    for suffix in ['', '-extraLarge']:
        assert height['long'+suffix] - height['available'+suffix] < 150, (theme, height)
    print(theme, 'update pages:', len(pages), 'panels with and without the dot: same bounds')
panels = ['claude', 'codex', 'claude-groups', 'claude-paused', 'claude-login', 'claude-missing', 'claude-unavailable', 'claude-stale',
          'claude-incomplete', 'claude-partly', 'claude-loading', 'claude-offline', 'claude-records-partial', 'claude-records-none',
          'claude-records-quiet', 'claude-records-busy', 'claude-records-unreadable', 'forecast', 'forecast-short', 'cooldown',
          'codex-partial', 'nothing-found', 'searching']
panels += [name+'-extraLarge' for name in ['claude-groups', 'claude-paused', 'claude-login', 'nothing-found']]
groups = ['normal', 'advanced', 'denied', 'missing', 'searching', 'paused', 'update', 'alerts-off', 'advanced-extraLarge', 'denied-extraLarge']
analyses = [name+suffix for name in ['claude', 'claude-project', 'claude-kept', 'claude-none', 'claude-off', 'claude-partial', 'codex-kept']
            for suffix in ['', '-extraLarge']]
weeklies = ['all', 'claude', 'codex', 'named', 'incomplete', 'sparse', 'empty', 'reading']
for theme in ['light', 'dark']:
    def bound(name):
        full = theme+'-'+name
        assert full in metrics and (root / (full+'.png')).stat().st_size > 0, 'missing preview: '+full
        return metrics[full]
    # Switching between three tools never moves the panel.
    for size in ['standard', 'extraLarge']:
        three = [bound('three-'+tool+'-'+size) for tool in ['claude', 'antigravity', 'codex']]
        assert three[0]['width'] == 340 and all(item == three[0] for item in three), (theme, size, three)
    for name in ['panel-'+name for name in panels] + ['compare-'+name for name in ['folded', 'open', 'rename', 'one', 'open-extraLarge']]:
        assert bound(name)['width'] == 340, (theme, name, bound(name))
    assert bound('compare-folded')['height'] < bound('compare-open')['height'], theme
    # Typing a name must not make its line jump.
    assert abs(bound('compare-rename')['height'] - bound('compare-open')['height']) <= 1, theme
    for name in groups:
        assert bound('settings-page-'+name)['width'] == 420, (theme, name)
    assert bound('settings-page-normal')['height'] < bound('settings-page-advanced')['height'], theme
    for name in analyses:
        assert bound('analysis-'+name) == {'width': 740, 'height': 600}, (theme, name)
    for name in ['weekly-'+name for name in weeklies] + ['weekly-extraLarge']:
        assert bound(name) == {'width': 460, 'height': 712}, (theme, name)
    # The shared picture has its own size on every screen; without figures there is none.
    for name in weeklies[:-2]:
        assert bound('weekly-card-'+name) == {'width': 1080, 'height': 1350}, (theme, name)
    for name in weeklies[-2:]:
        assert theme+'-weekly-card-'+name not in metrics, (theme, name)
    print(theme, 'three tools:', len(panels), 'panels', len(groups), 'settings pages', len(analyses), 'analysis pages', len(weeklies)+1, 'weekly windows')
if len(sys.argv) > 2:
    previous = json.loads((pathlib.Path(sys.argv[2]) / 'render-metrics.json').read_text(encoding='utf-8'))
    for theme in ['light', 'dark']:
        before = previous[theme+'-green']['height']
        after = metrics[theme+'-green']['height']
        assert after <= before * .85, (theme, before, after)
        print(theme, 'compact panel reduction:', round((1-after/before)*100, 1), '%')
print('PASS: changing font size preserves actual panel bounds')
