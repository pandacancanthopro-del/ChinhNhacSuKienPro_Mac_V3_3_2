"""Static wiring checks. Native display, AppKit layout and playback require a real Mac."""
from pathlib import Path
import re
root=Path(__file__).resolve().parents[1]/'Sources'
dock=(root/'SingleScreenDock.swift').read_text()
tv=(root/'TVPlayback.swift').read_text()
main=(root/'main.swift').read_text()
support=(root/'StageSupport.swift').read_text()
model=(root/'StabilityModel.swift').read_text()
# One playback engine and one video host, regardless of dock state.
assert 'WKWebView(' not in dock and 'AVPlayer(' not in dock
assert 'stageSurface.videoHost.addSubview(web)' in tv
assert 'stageSurface.videoHost.addSubview(view)' in tv
assert 'stageSurface.removeDock()' in tv
assert 'videoHost.frame=NSRect(x:0,y:h' in dock
assert 'collapsed ? 40:200' in model
# Existing transport, queue, gain, effects are used, not duplicated.
for call in ('playTV','pauseTV','stopTV','nextQueueSong','back10','forward10',
             'toggleDuck','toggleMusicMute','changeVolume','effectVolume','playEffectNamed','stopEffect'):
    assert re.search(r'\.'+call+r'\(',dock), call
assert 'c.queue.firstIndex(where:{$0.id.uuidString==id})' in dock
assert 'seekGeneration != c.currentPlaybackID' in dock
assert 'tv?.refreshDockSources()' in main
assert 'tv?.refreshDockPlayback()' in main
# Independent audience display stays clean; use safe frame on the shared display.
assert 'let active=operatorScreen ?? primary' in model and 'return target==active' in model
assert 'let frame=shared ? screen.visibleFrame:screen.frame' in support
assert 'configureStagePresentation(t,on:screen)' in main
assert 'configureStagePresentation(t,on:screen)' in support
operator=support.split('@objc func showStageOperator()',1)[1].split('func presentAfterOperatorPlay()',1)[0]
assert 'makeKeyAndOrderFront' in operator
assert not re.search(r'closeTV\(|\.play\(|\.command\(',operator)
assert 'MÀN PHÁT' in main and '#selector(showStageOutput)' in main
assert 'collapsed=value;bodyStack.isHidden=value' in dock
assert 'Hiện điều khiển' in dock and 'Tắt LED · ESC' in dock
print('PASS: shared-screen dock static wiring, common video host, transport, stable IDs, controls visibility, operator return')
