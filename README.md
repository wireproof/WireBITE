<p align="center"><img src="WireBITE/Assets.xcassets/HeaderIcon.imageset/Icon.png" width="100" alt="WireBITE icon"></p>
<h1 align="center">WireBITE</h1>
<p align="center"><strong>A Bluetooth remote for the SDFH04 heated lunchbox</strong><br>iPhone · Apple Watch · Home Screen widget</p>

![WireBITE in landscape with all six controls visible](Screenshots/inside-landscape.jpg)

WireBITE connects directly to your lunchbox over Bluetooth Low Energy. Check the battery, set a temperature, and choose when heating starts, all from one screen. No account or cloud service is required.

## Read the dashboard

The thermometer shows the **target**. The play tile shows the **temperature reported by the lunchbox**. In the example above, the target is 183°F and the sensor reads 73°F. The heater is off.

| Control | What it does |
| --- | --- |
| Power & battery | Switch power, check charge, and see estimated runtime when enough readings are available. |
| Temperature | Adjust the target with − and +, then tap ✓ to send it. Tap × to discard the change. |
| Delay | Set the time **until heating starts**. Choose 00:00 for an immediate start. |
| Play & stop | Review the settings before starting. The play icon becomes a stop square during operation. |
| MAX | Confirm to start heating immediately at 248°F (120°C). |

## Two screens, one remote

| Cover portrait | Inside portrait | Inside with live activity |
| :---: | :---: | :---: |
| ![Compact cover controls](Screenshots/cover-portrait.jpg) | ![Expanded portrait controls](Screenshots/inside-portrait.jpg) | ![Portrait with system activity visible](Screenshots/inside-compact.jpg) |

Rotate the cover display to put power and battery on the left, temperature controls in the middle, and playback and delay on the right.

![Full-screen landscape on the cover display](Screenshots/cover-landscape.jpg)

## Get connected

1. Open `WireBITE.xcodeproj` in Xcode with the iOS 27.1 or newer SDK. Select your signing team and unique bundle identifiers for the app, widget, and Watch companion. Keep the companion identifiers in sync.
2. **Configure your own SDFH04 before using controls.** The public source leaves `deviceID` empty in [LunchboxIdentity.swift](WireBITE/LunchboxIdentity.swift). Enter your unit’s six manufacturer-data suffix bytes as a Swift byte array after verifying they match the six bytes immediately before the final zero in its 26-byte HS3 status response. Leave this empty if you cannot verify the match.
3. Build for an iPhone running iOS 17 or later. Power on the lunchbox, tap **Connect**, and choose your device while its Bluetooth indicator blinks. WireBITE remembers the last verified lunchbox.
4. The optional Watch companion requires watchOS 10 or later and communicates through the iPhone. Widget shortcuts open the phone app for review.

**Compatibility** · Developed with an SDFH04 advertising as `SK-LunchBox-02`. A matching device name alone does not establish compatibility. The reported sensor temperature is not a food thermometer reading.
