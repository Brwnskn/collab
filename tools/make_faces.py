"""Draws the made-up faces in app/assets/faces, one for each AI. None of them is a real person.
Run it from the repository's main folder. It needs pycairo. The background stays clear, because the app puts the AI's color there."""
import cairo, math, pathlib

S = 192
def rgb(h, k=1.0): return tuple(min(1, max(0, int(h[i:i+2], 16) / 255 * k)) for i in (0, 2, 4))
def ellipse(c, x, y, rx, ry):
    c.save(); c.translate(x, y); c.scale(rx, ry); c.new_sub_path(); c.arc(0, 0, 1, 0, 2 * math.pi); c.restore()
def head(c):
    c.move_to(61, 78)
    c.curve_to(60, 44, 132, 44, 131, 78)
    c.curve_to(132, 104, 124, 122, 110, 133)
    c.curve_to(101, 140, 91, 140, 82, 133)
    c.curve_to(68, 122, 60, 104, 61, 78)
    c.close_path()

def face(name, skin, hair, style, eyes='3a2418', top='46556b', lip=None, brow=None, beard=None, female=False, glasses=False, narrow=1.0, age=0):
    im = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S); c = cairo.Context(im)
    c.translate(96, 90); c.scale(1.2, 1.2); c.translate(-96, -88)  # Close enough to see at a small size.
    lip = lip or skin; brow = brow or hair
    hr, sk = rgb(hair), rgb(skin)
    # Hair behind the head
    c.set_source_rgb(*rgb(hair, .82))
    if style == 'long':
        c.move_to(52, 80); c.curve_to(46, 24, 146, 24, 140, 80); c.curve_to(143, 118, 148, 140, 144, 160); c.curve_to(120, 168, 72, 168, 48, 160); c.curve_to(44, 140, 49, 118, 52, 80); c.fill()
    if style == 'bob':
        c.move_to(50, 82); c.curve_to(44, 26, 148, 26, 142, 82); c.curve_to(144, 108, 142, 124, 134, 132); c.line_to(58, 132); c.curve_to(50, 124, 48, 108, 50, 82); c.fill()
    if style == 'curly':
        for x, y, r in [(96,48,30),(70,54,24),(122,54,24),(54,76,20),(138,76,20),(50,100,19),(142,100,19),(56,122,17),(136,122,17),(84,42,22),(110,42,22)]:
            ellipse(c, x, y, r, r); c.fill()
    if style == 'bun':
        ellipse(c, 96, 26, 20, 17); c.fill(); ellipse(c, 96, 74, 42, 40); c.fill()
    # Shoulders and neck
    g = cairo.LinearGradient(0, 145, 0, 192); g.add_color_stop_rgb(0, *rgb(top, 1.12)); g.add_color_stop_rgb(1, *rgb(top, .85))
    c.set_source(g); c.move_to(20, 200); c.curve_to(24, 164, 54, 156, 78, 151); c.line_to(114, 151); c.curve_to(138, 156, 168, 164, 172, 200); c.close_path(); c.fill()
    g = cairo.LinearGradient(0, 122, 0, 164); g.add_color_stop_rgb(0, *rgb(skin, .72)); g.add_color_stop_rgb(1, *rgb(skin, .93))
    c.set_source(g); c.move_to(79, 120); c.line_to(113, 120); c.curve_to(112, 145, 115, 151, 121, 154); c.curve_to(110, 171, 82, 171, 71, 154); c.curve_to(77, 151, 80, 145, 79, 120); c.fill()
    # Ears
    for x, d in ((60, -1), (132, 1)):
        if style in ('long', 'bob', 'curly'): break
        c.set_source_rgb(*rgb(skin, .9)); ellipse(c, x, 89, 7, 12); c.fill()
        c.set_source_rgba(*rgb(skin, .66), .7); ellipse(c, x + d, 89, 3, 7); c.fill()
    # Head, lit from the upper left
    head(c); g = cairo.RadialGradient(82, 74, 8, 96, 92, 62)
    g.add_color_stop_rgb(0, *rgb(skin, 1.09)); g.add_color_stop_rgb(.55, *sk); g.add_color_stop_rgb(1, *rgb(skin, .78))
    c.set_source(g); c.fill()
    c.save(); head(c); c.clip()
    for x in (76, 116):  # cheeks
        g = cairo.RadialGradient(x, 107, 1, x, 107, 15); g.add_color_stop_rgba(0, *rgb('c8584a'), .22 if female else .14); g.add_color_stop_rgba(1, *rgb('c8584a'), 0)
        c.set_source(g); c.rectangle(x-15, 92, 30, 30); c.fill()
    for x in (79, 113):  # eye sockets
        g = cairo.RadialGradient(x, 84, 2, x, 84, 14); g.add_color_stop_rgba(0, *rgb(skin, .6), .34); g.add_color_stop_rgba(1, *rgb(skin, .6), 0)
        c.set_source(g); c.rectangle(x-15, 69, 30, 30); c.fill()
    if beard:
        c.set_source_rgba(*rgb(beard), .84)
        c.move_to(60, 92); c.curve_to(64, 104, 72, 107, 80, 107); c.curve_to(88, 105, 104, 105, 112, 107); c.curve_to(120, 107, 128, 104, 132, 92); c.line_to(134, 142); c.line_to(58, 142); c.close_path(); c.fill()
    c.restore()
    # Eyes
    for x in (79, 113):
        w, h = 8.4, 4.7 * narrow
        c.save(); c.move_to(x-w, 86); c.curve_to(x-4, 86-h*1.45, x+4, 86-h*1.45, x+w, 85.5); c.curve_to(x+4, 86+h, x-4, 86+h, x-w, 86); c.close_path()
        c.set_source_rgb(.965, .95, .935); c.fill_preserve(); c.clip()
        c.set_source_rgb(*rgb(eyes)); ellipse(c, x, 85.4, 4.4, 4.4); c.fill()
        c.set_source_rgb(.05, .04, .04); ellipse(c, x, 85.4, 2.1, 2.1); c.fill()
        c.set_source_rgba(1, 1, 1, .9); ellipse(c, x-1.6, 83.6, 1.1, 1.1); c.fill(); c.restore()
        c.set_source_rgb(*rgb('20130e')); c.set_line_width(2.3 if female else 1.5); c.set_line_cap(cairo.LINE_CAP_ROUND)
        c.move_to(x-w, 86); c.curve_to(x-4, 86-h*1.45, x+4, 86-h*1.45, x+w, 85.5); c.stroke()
        c.set_source_rgba(*rgb(skin, .55), .5); c.set_line_width(1); c.move_to(x-6, 78.5); c.curve_to(x-3, 76.5, x+3, 76.5, x+7, 79); c.stroke()
        d = -1 if x < 96 else 1
        c.set_source_rgba(*rgb(brow, .9), .92); c.set_line_width(2.6 if female else 4)
        c.move_to(x-d*8, 74.5); c.curve_to(x-d*2, 70.5, x+d*4, 70, x+d*10, 74); c.stroke()
        if age:
            c.set_source_rgba(*rgb(skin, .6), .5); c.set_line_width(1.1); c.move_to(x-6, 93); c.curve_to(x-2, 95.5, x+3, 95.5, x+7, 93); c.stroke()
    # Nose
    c.set_source_rgba(*rgb(skin, .62), .55); c.set_line_width(1.7)
    c.move_to(92, 86); c.curve_to(91, 96, 89, 101, 88.5, 104); c.stroke()
    c.set_source_rgba(*rgb(skin, .55), .75); c.move_to(88, 104.5); c.curve_to(90, 108.5, 94, 106.5, 96, 108); c.curve_to(98, 106.5, 102, 108.5, 104, 104.5); c.stroke()
    c.set_source_rgba(1, 1, 1, .16); ellipse(c, 95, 97, 2.4, 7); c.fill()
    # Mouth, a slight smile
    lc = rgb(lip)
    c.set_source_rgb(*[v * .86 for v in lc]); c.move_to(83, 119.5); c.curve_to(89, 115.5, 93, 115.5, 96, 117); c.curve_to(99, 115.5, 103, 115.5, 109, 119.5); c.curve_to(101, 121.5, 91, 121.5, 83, 119.5); c.fill()
    c.set_source_rgb(*lc); c.move_to(84, 120); c.curve_to(91, 122, 101, 122, 108, 120); c.curve_to(103, 127, 89, 127, 84, 120); c.fill()
    c.set_source_rgba(.22, .08, .07, .75); c.set_line_width(1.4); c.move_to(82, 118.8); c.curve_to(90, 122, 102, 122, 110, 118.8); c.stroke()
    if age:
        c.set_source_rgba(*rgb(skin, .6), .5); c.set_line_width(1.3)
        for d in (-1, 1): c.move_to(96+d*11, 105); c.curve_to(96+d*17, 110, 96+d*18, 115, 96+d*18, 119); c.stroke()
    # Hair in front
    g = cairo.LinearGradient(60, 30, 130, 90); g.add_color_stop_rgb(0, *rgb(hair, 1.3)); g.add_color_stop_rgb(1, *rgb(hair, .85)); c.set_source(g)
    if style in ('long', 'bob', 'side'):
        y = 104 if style != 'side' else 84
        c.move_to(56, y); c.curve_to(48, 22, 144, 22, 136, y); c.curve_to(132, 92, 130, 78, 126, 70); c.curve_to(110, 68, 92, 62, 82, 52); c.curve_to(78, 64, 68, 72, 66, 80); c.curve_to(63, 88, 61, 96, 56, y); c.fill()
    if style == 'short':
        c.move_to(59, 82); c.curve_to(50, 30, 142, 28, 133, 82); c.curve_to(130, 76, 129, 70, 126, 64); c.curve_to(112, 58, 86, 58, 67, 64); c.curve_to(63, 70, 62, 76, 59, 82); c.fill()
    if style == 'crop':
        c.move_to(60, 78); c.curve_to(54, 33, 138, 33, 132, 78); c.curve_to(129, 72, 127, 66, 124, 61); c.curve_to(110, 55, 82, 55, 68, 61); c.curve_to(65, 66, 63, 72, 60, 78); c.fill()
    if style == 'curly':
        for x, y, r in [(74,54,13),(90,49,14),(107,49,14),(121,56,12),(62,68,10),(131,69,10)]:
            ellipse(c, x, y, r, r * .85); c.fill()
    if style == 'bun':
        c.move_to(58, 86); c.curve_to(50, 30, 142, 30, 134, 86); c.curve_to(131, 74, 124, 62, 96, 56); c.curve_to(68, 62, 61, 74, 58, 86); c.fill()
    if style == 'long':
        for d in (-1, 1):
            x = 96 + d * 40; c.move_to(x, 84); c.curve_to(96+d*36, 112, 96+d*38, 138, 96+d*33, 158); c.curve_to(96+d*44, 162, 96+d*50, 156, 96+d*49, 140); c.curve_to(96+d*47, 116, 96+d*46, 98, x, 84); c.fill()
    if glasses:
        c.set_source_rgb(.13, .12, .12); c.set_line_width(2.4)
        for x in (79, 113):
            c.save(); c.translate(x, 86); c.scale(13, 10.5); c.new_sub_path(); c.arc(0, 0, 1, 0, 2 * math.pi); c.restore(); c.stroke()
        c.move_to(92, 85); c.curve_to(95, 83, 97, 83, 100, 85); c.stroke()
    im.write_to_png(str(pathlib.Path('app/assets/faces') / f'{name}.png'))

face('chatgpt', '7a4a30', '1c1412', 'curly', top='e8dcc6', lip='8c3f39', female=True)
face('claude', 'eec3a2', '6b4426', 'side', eyes='4b6a80', top='2f3f55', lip='c07a68')
face('gemini', 'f0cba6', '17120f', 'long', top='f2efe9', lip='c2605c', female=True, narrow=.78)
face('perplexity', 'b27c52', '16100d', 'short', top='6e3b3b', lip='99584a', beard='1d1410')
face('gpt-oss', '5d3722', '120d0b', 'crop', top='c9b48a', lip='6f3b33')
face('gemini-flash', 'e6bb91', '14100e', 'short', top='39424e', lip='b8705e', narrow=.76, glasses=True)
face('mistral-small', 'f3cfb3', 'b5793f', 'bob', eyes='5a7350', top='3d5a4c', lip='c4625c', brow='8a5a30', female=True)
face('eurollm', 'ecc2a4', 'b9b6b1', 'short', eyes='56707f', top='4a4038', lip='b87766', brow='8f8b86', age=1, glasses=True)
face('apertus', 'd3a077', '2a1a12', 'bun', eyes='4a3018', top='8c5a3c', lip='b05a50', female=True)
face('sea-lion', 'c48e63', '17110e', 'bob', top='e3d3bb', lip='a9544b', female=True, narrow=.85)
face('ollama', 'd9a981', '6f6a66', 'side', eyes='4a5a3c', top='5b6338', lip='a8604f', brow='5b5652', age=1)
# Dec 29, 2026: one for every other AI in the list.
face('nemotron', 'ecc2a4', '1c1412', 'curly', top='7a5a86', lip='b05a50', female=True, narrow=0.82)
face('gemma', 'd9a981', '8f8b86', 'side', top='5b6338', age=1)
face('intellect', '7a4a30', '1c1412', 'bob', top='c9b48a', lip='b05a50', female=True, glasses=True)
face('lfm', 'e6bb91', '8a5a30', 'curly', top='8c5a3c', glasses=True)
face('flint', '8f5b3a', '1c1412', 'side', top='4a4038', lip='b05a50', female=True, glasses=True)
face('particle', 'f0cba6', 'b5793f', 'side', top='2f3f55')
face('cohere', 'c48e63', '1c1412', 'side', top='3d5a4c', lip='b05a50', female=True)
face('grok', 'f3cfb3', 'c9a26a', 'curly', top='7a5a86')
face('meta-ai', 'd3a077', '8a5a30', 'bob', top='2f3f55', lip='b05a50', female=True, glasses=True)
face('llama', '7a4a30', '17120f', 'curly', top='3d5a4c')
face('nova', 'f0cba6', '6b4426', 'side', top='3d5a4c', lip='b05a50', female=True)
face('ergo', '8f5b3a', '2a1a12', 'crop', top='2f3f55', beard='2a1a12')
face('beam', 'eec3a2', 'b5793f', 'side', top='3d5a4c', lip='b05a50', female=True)
face('savant', 'd3a077', '17120f', 'short', top='46556b', narrow=0.78)
face('glimpse', 'f3cfb3', '8f8b86', 'long', top='46556b', age=1, lip='b05a50', female=True)
face('bonsai', 'f0cba6', '2a1a12', 'crop', top='e3d3bb', glasses=True)
face('ripple', '8f5b3a', '17120f', 'bob', top='8c5a3c', lip='b05a50', female=True, glasses=True)
face('mercury', 'eec3a2', '17120f', 'curly', top='8c5a3c', beard='17120f', narrow=0.9)
face('trinity', 'd3a077', '1c1412', 'side', top='2f3f55', lip='b05a50', female=True, narrow=0.9)
face('laguna', 'f3cfb3', '17120f', 'side', top='5b6338', beard='17120f', narrow=0.82)
face('bielik', 'd9a981', '1c1412', 'bun', top='46556b', lip='b05a50', female=True, narrow=0.82)
face('sabia', 'b27c52', '2a1a12', 'long', top='3d5a4c', lip='b05a50', female=True, glasses=True)
face('jamba', '8f5b3a', '2a1a12', 'side', top='5b6338', beard='2a1a12', glasses=True)
face('granite', 'e6bb91', 'c9a26a', 'bun', top='4a4038', lip='b05a50', female=True)
face('inkling', 'b27c52', '17120f', 'curly', top='46556b')
face('reka', 'f3cfb3', 'c9a26a', 'bob', top='4a4038', lip='b05a50', female=True)
face('palmyra', 'd9a981', '2a1a12', 'short', top='e3d3bb', beard='2a1a12')
face('glm', '7a4a30', '17120f', 'side', top='3d5a4c', lip='b05a50', female=True)
face('deepseek', 'e6bb91', '17120f', 'crop', top='c9b48a', beard='17120f', narrow=0.82)
face('qwen', 'b27c52', '2a1a12', 'curly', top='2f3f55', lip='b05a50', female=True)
face('kimi', 'ecc2a4', 'b5793f', 'curly', top='2f3f55', beard='b5793f', glasses=True)
face('minimax', 'd3a077', '1c1412', 'curly', top='6e3b3b', lip='b05a50', female=True, narrow=0.78)
face('step', '5d3722', '17120f', 'crop', top='46556b', beard='17120f')
face('mimo', 'd9a981', '8a5a30', 'long', top='2f3f55', lip='b05a50', female=True)
face('hunyuan', '5d3722', '2a1a12', 'side', top='5b6338')
face('ernie', 'f0cba6', '6b4426', 'long', top='7a5a86', lip='b05a50', female=True)
face('doubao', 'b27c52', '17120f', 'crop', top='4a4038', beard='17120f')
face('ling', 'f3cfb3', 'b5793f', 'bob', top='8c5a3c', lip='b05a50', female=True)
face('solar', 'd3a077', '8f8b86', 'short', top='8c5a3c', age=1)
face('motif', 'f3cfb3', '8a5a30', 'curly', top='4a4038', lip='b05a50', female=True)
face('midm', 'd9a981', '4a2f1e', 'side', top='4a4038')
face('sakana', 'b27c52', '2a1a12', 'bob', top='8c5a3c', lip='b05a50', female=True)
face('plamo', 'eec3a2', 'c9a26a', 'side', top='46556b')
face('typhoon', 'c48e63', '17120f', 'long', top='2f3f55', lip='b05a50', female=True)
face('sarvam', 'eec3a2', '8a5a30', 'curly', top='7a5a86', glasses=True)
face('copilot', 'e6bb91', '17120f', 'long', top='7a5a86', lip='b05a50', female=True, narrow=0.78)
face('pi', '8f5b3a', '2a1a12', 'curly', top='3d5a4c', beard='2a1a12')
face('lumo', 'ecc2a4', '17120f', 'side', top='5b6338', lip='b05a50', female=True, glasses=True, narrow=0.78)
face('alice', 'c48e63', '2a1a12', 'curly', top='5b6338')
face('hyperclova', 'ecc2a4', '8a5a30', 'bob', top='6e3b3b', lip='b05a50', female=True)
face('rakuten', 'd3a077', '6b4426', 'short', top='7a5a86', beard='6b4426')
