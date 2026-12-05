import json, sys
src = open('/tmp/sinan-bench/tools/cdp.py').read().split('\ncmd = sys.argv[1]')[0]
ns = {}; exec(src, ns)
for label, port in (('Chrome 158', 9333), ('司南 old .45', 9334)):
    c = ns['Conn'](ns['browser_ws'](port))
    info = c.call('SystemInfo.getInfo'); feat = {}
    try: feat = c.call('SystemInfo.getFeatureStatus').get('featureStatus', {})
    except Exception as e: feat = {'err': str(e)[:80]}
    c.ws.close()
    g = info.get('gpu', {})
    devs = [(d.get('vendorString'), d.get('deviceString'), (d.get('auxAttributes') or {}).get('glRenderer')) for d in g.get('devices', [])][:3]
    print('==', label)
    print('  devices:', devs)
    print('  aux:', {k: (g.get('auxAttributes') or {}).get(k) for k in ('glRenderer', 'displayType', 'passthroughCmdDecoder', 'gpuSharedPreferences', 'inProcessGpu', 'sandboxed')})
    print('  features:', {k: v for k, v in feat.items() if k in ('gpu_compositing', 'rasterization', 'gpu_rasterization', 'accelerated_2d_canvas', 'webgl', 'webgl2', 'canvas_oop_rasterization', 'protected_video_decode', 'video_decode', 'multiple_raster_threads', 'oop_rasterization', 'use_gl', 'viz_hit_test', 'gpu_watchdog', 'skia_renderer', 'metal')})
