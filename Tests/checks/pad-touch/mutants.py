import os, sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import module

M = [
    ("a tap that travels as far as UIKit's", 'iOSClient/PadTouch.swift', 'tapTravel: CGFloat = 5', 'tapTravel: CGFloat = 45'),
    ('no roll at all', 'iOSClient/PadTouch.swift', 'tapTravel: CGFloat = 5', 'tapTravel: CGFloat = 2'),
    ('a tap of half a second', 'iOSClient/PadTouch.swift', 'tapTime = 0.3', 'tapTime = 0.5'),
    ('a hasty tap only', 'iOSClient/PadTouch.swift', 'tapTime = 0.3', 'tapTime = 0.1'),
    ('a second landing whenever', 'iOSClient/PadTouch.swift', 'time - $0.time <= Self.again && ', ''),
    ('a second landing anywhere', 'iOSClient/PadTouch.swift', ' && hypot(p.x - $0.at.x, p.y - $0.at.y) <= Self.againNear', ''),
    ('no second landing', 'iOSClient/PadTouch.swift', '        tapped = (from, time)\n', ''),
    ('the tap remembered for good', 'iOSClient/PadTouch.swift', '        tapped = nil\n        start = p', '        start = p'),
    ('the pointer free on the second landing', 'iOSClient/PadTouch.swift', 'second && !pressed ? Self.tapTravel : Self.slop', 'Self.slop'),
    ('a second landing rests as long as a first', 'iOSClient/PadTouch.swift', 'second ? Self.holdAgain : Self.hold', 'Self.hold'),
    ('a move presses with no tap before', 'iOSClient/PadTouch.swift', 'guard second, !pressed, !spoiled, travel', 'guard !pressed, !spoiled, travel'),
    ('pressed at every move', 'iOSClient/PadTouch.swift', 'guard second, !pressed, !spoiled, travel', 'guard second, !spoiled, travel'),
    ('a spoiled second drags', 'iOSClient/PadTouch.swift', 'guard second, !pressed, !spoiled, travel', 'guard second, !pressed, travel'),
    ('a creeping finger takes hold', 'iOSClient/PadTouch.swift', ', travel <= slop else', '  else'),
    ('a spoiled finger takes hold', 'iOSClient/PadTouch.swift', 'guard start != nil, !pressed, !spoiled, time', 'guard start != nil, !pressed, time'),
    ('a spoiled tap clicks', 'iOSClient/PadTouch.swift', 'guard !spoiled, travel <= Self.tapTravel, time', 'guard travel <= Self.tapTravel, time'),
    ('a tap that moved clicks', 'iOSClient/PadTouch.swift', 'guard !spoiled, travel <= Self.tapTravel, time', 'guard !spoiled, time'),
    ('the button stays down', 'iOSClient/PadTouch.swift', 'if pressed { pressed = false; return .release }', 'if pressed { pressed = false; return nil }'),
    ('taken away, the button stays', 'iOSClient/PadTouch.swift', 'return pressed ? .release : nil', 'return nil'),
    ('a spoiled tap counts for the next', 'iOSClient/PadTouch.swift', 'spoiled = true; tapped = nil', 'spoiled = true'),
]
sys.exit(0 if module.mutate("pad-touch", M, sys.argv[1]) else 1)
