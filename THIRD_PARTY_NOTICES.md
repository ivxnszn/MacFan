# Third-party notices

MacFan’s SMC protocol layout, command discovery, Apple-silicon mode keys, and `Ftst` unlock sequence were independently implemented using the published MIT-licensed research in [agoodkind/macos-smc-fan](https://github.com/agoodkind/macos-smc-fan) as a technical reference. That project documents Apple-silicon SMC fan-control research and its associated safety limitations.

The following MIT-licensed projects were read as public references for Apple Silicon thermal monitoring. MacFan does not include their source code:

- [macmon](https://github.com/vladkens/macmon) — Apple Silicon power and temperature readings
- [mactop](https://github.com/metaspartan/mactop) — Apple Silicon sensors, fans, and power
- [Stats](https://github.com/exelban/stats) — menu-bar sensor presentation and SMC temperature keys
- [MacThrottle](https://github.com/angristan/MacThrottle) — thermal-pressure observation through `com.apple.system.thermalpressurelevel`

Titles and large figures use Jersey 10 and Jersey 25, by the Soft Type Project Authors, and Geist Pixel, by Vercel in collaboration with basement.studio. All three are licensed under the SIL Open Font License 1.1. The fonts and their licenses are in `MacFan/Resources/Fonts/`. Jersey 25 and Geist Pixel are reduced to the characters MacFan needs.

MacFan does not include code, binaries, XPC services, or privileged helpers from Macs Fan Control, TG Pro, MacPulse, or any other commercial fan-control application.
