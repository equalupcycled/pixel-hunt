#!/usr/bin/env python3
"""Generate the iOS (iPhone-only) app icon set and launch screen from the existing PWA / Android art.

Source: icons/icon-512.png (the same pixel-art duck-in-crosshair used for the web, Android and Play listing).
Output (all under ios/App/App/):
  Assets.xcassets/AppIcon.appiconset/*.png + Contents.json   (full iPhone set + 1024 App Store icon, opaque, no alpha)
  Base.lproj/LaunchScreen.storyboard                          (solid #0d1b2a, same as the Android splash)
Re-run any time the art changes:  python3 tools/make-ios-assets.py
"""
import json
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'icons' / 'icon-512.png'
APP = ROOT / 'ios' / 'App' / 'App'
SET = APP / 'Assets.xcassets' / 'AppIcon.appiconset'
BG = '#0d1b2a'  # android/app/src/main/res/values/colors + splash

# (point size, scale) for iPhone
ICONS = [(20, 2), (20, 3), (29, 2), (29, 3), (40, 2), (40, 3), (60, 2), (60, 3)]

def main():
    src = Image.open(SRC).convert('RGB')           # opaque: the App Store rejects icons with alpha
    big = src.resize((1024, 1024), Image.Resampling.NEAREST)  # exact 2x of the pixel art, stays crisp
    if SET.exists():
        for f in SET.glob('*'):
            f.unlink()
    SET.mkdir(parents=True, exist_ok=True)
    images = []
    for pt, sc in ICONS:
        px = pt * sc
        name = f'AppIcon-{pt}@{sc}x.png'
        big.resize((px, px), Image.Resampling.LANCZOS).save(SET / name, optimize=True)
        images.append({'idiom': 'iphone', 'size': f'{pt}x{pt}', 'scale': f'{sc}x', 'filename': name})
    big.save(SET / 'AppIcon-1024.png', optimize=True)
    images.append({'idiom': 'ios-marketing', 'size': '1024x1024', 'scale': '1x', 'filename': 'AppIcon-1024.png'})
    (SET / 'Contents.json').write_text(json.dumps({'images': images, 'info': {'author': 'xcode', 'version': 1}}, indent=2) + '\n')

    # Launch screen: solid colour matching the Android splash + the WebView background (no image asset needed).
    splash = APP / 'Assets.xcassets' / 'Splash.imageset'
    if splash.exists():
        for f in splash.glob('*'):
            f.unlink()
        splash.rmdir()
    r, g, b = (int(BG[i:i + 2], 16) / 255 for i in (1, 3, 5))
    (APP / 'Base.lproj' / 'LaunchScreen.storyboard').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<document type="com.apple.InterfaceBuilder3.CocoaTouch.Storyboard.XIB" version="3.0" toolsVersion="21701" targetRuntime="iOS.CocoaTouch" propertyAccessControl="none" useAutolayout="YES" launchScreen="YES" useTraitCollections="YES" useSafeAreas="YES" colorMatched="YES" initialViewController="01J-lp-oVM">
    <device id="retina6_1" orientation="portrait" appearance="light"/>
    <dependencies>
        <deployment identifier="iOS"/>
        <plugIn identifier="com.apple.InterfaceBuilder.IBCocoaTouchPlugin" version="21679"/>
        <capability name="Safe area layout guides" minToolsVersion="9.0"/>
        <capability name="documents saved in the Xcode 8 format" minToolsVersion="8.0"/>
    </dependencies>
    <scenes>
        <scene sceneID="EHf-IW-A2E">
            <objects>
                <viewController id="01J-lp-oVM" sceneMemberID="viewController">
                    <view key="view" contentMode="scaleToFill" id="snD-IY-ifK">
                        <rect key="frame" x="0.0" y="0.0" width="414" height="896"/>
                        <autoresizingMask key="autoresizingMask" widthSizable="YES" heightSizable="YES"/>
                        <color key="backgroundColor" red="{r:.4f}" green="{g:.4f}" blue="{b:.4f}" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>
                    </view>
                </viewController>
                <placeholder placeholderIdentifier="IBFirstResponder" id="iYj-Kq-Ea1" userLabel="First Responder" sceneMemberID="firstResponder"/>
            </objects>
            <point key="canvasLocation" x="53" y="375"/>
        </scene>
    </scenes>
</document>
''')
    print('Wrote', len(images), 'icon images and the launch screen under', APP)

if __name__ == '__main__':
    main()
