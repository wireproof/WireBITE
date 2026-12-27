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

| Cover portrait | Inside portrait | Settings |
| :---: | :---: | :---: |
| ![Compact cover controls](Screenshots/cover-portrait.jpg) | ![Expanded portrait controls](Screenshots/inside-portrait.jpg) | ![Temperature units, battery level and lunchbox status](Screenshots/settings.jpg) |

Open **Settings** to switch between °F and °C, sync the lunchbox display, and check the latest battery and heater readings.

Rotate the cover display to put power and battery on the left, temperature controls in the middle, and playback and delay on the right.

![Full-screen landscape on the cover display](Screenshots/cover-landscape.jpg)

## Get connected

1. [Download the unsigned IPA](https://github.com/wireproof/WireBITE/releases/latest) and sign the app and embedded targets, or build the Xcode project with your own signing team and matching bundle identifiers.
2. Power on your SDFH04 and select **Connect**. Choose your own SK-LunchBox-02. If several identical devices are nearby, isolate yours before continuing.
3. Choose **Verify and connect**. WireBITE compares the Bluetooth advertisement with the device’s status packet and remembers the match locally. No source edits are required. A missing match keeps heating controls unavailable. This compatibility check is not secure pairing.
4. Review the target and delay before confirming Start. MAX starts immediately after confirmation. Stay nearby and check the physical panel. If a command is unconfirmed, use the physical controls.

The optional Watch companion requires watchOS 10 or later and communicates through the iPhone. Widget shortcuts open the phone app for review.

**Compatibility** · Developed with an SDFH04 advertising as `SK-LunchBox-02`. A matching device name alone does not establish compatibility. The reported sensor temperature is not a food thermometer reading.
