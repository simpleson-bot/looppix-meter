#!/usr/bin/env python3
"""Validate the bounds of actual native renders, rather than source constants."""
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
metrics = json.loads((root / 'render-metrics.json').read_text())
for theme in ['light', 'dark']:
    names = [theme+'-font-'+size for size in ['small','standard','large','extraLarge']]
    bounds = [metrics[name] for name in names]
    assert all(bound == bounds[0] for bound in bounds), (theme, bounds)
    assert bounds[0]['width'] == 340, (theme, bounds)
    print(theme, 'all four font sizes:', bounds[0])
    controlNames = [theme+'-controls-'+size for size in ['small','standard','large','extraLarge']]
    if all(name in metrics for name in controlNames):
        controls = [metrics[name] for name in controlNames]
        assert all(bound == controls[0] for bound in controls), (theme, controls)
        print(theme, 'all control font sizes:', controls[0])
if len(sys.argv) > 2:
    previous = json.loads((pathlib.Path(sys.argv[2]) / 'render-metrics.json').read_text())
    for theme in ['light', 'dark']:
        before = previous[theme+'-green']['height']
        after = metrics[theme+'-green']['height']
        assert after <= before * .85, (theme, before, after)
        print(theme, 'compact panel reduction:', round((1-after/before)*100, 1), '%')
print('PASS: changing font size preserves actual panel bounds')
