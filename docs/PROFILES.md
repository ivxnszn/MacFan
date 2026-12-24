# Add your Mac

A hardware profile lists the SMC sensor keys and fan names for one model identifier. It contains no serial number, user name, or local path.

Export a profile from Machine, or run:

```sh
macfan --profile
```

Save the JSON as `Profiles/<model-identifier>.json`. Continuous integration validates every file in that folder against schema version 1:

- `schemaVersion` is 1
- `modelIdentifier` is present
- each sensor key is four characters and unique
- each fan has a non-negative index and a name

`Profiles/example.json` shows the schema only. Replace it with a profile exported from the Mac you are adding.

Do not add personal telemetry, screenshots of a private desktop, or signing material.
