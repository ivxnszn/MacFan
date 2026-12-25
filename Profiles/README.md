# Name the sensors of your Mac

Apple does not document the temperature sensors of a Mac. Each one has a four-character key, such as `Tp0P`, and each model has its own set. MacFan knows the most common keys. A profile adds the others for one model, and gives them names people understand.

MacFan ships every profile in this folder. On a Mac that has one, the Machine page and the CSV export use its names, and show the extra sensors it lists. Those extra sensors never drive an alert or a fan.

## Add a Mac

You do not need Xcode, or Git.

1. In MacFan, open **Machine** and choose **Name this Mac's sensors**. MacFan copies the list of sensors and opens the right page on GitHub. In a terminal, `macfan --profile` prints the same list.
2. Paste the list on that page.
3. A sensor that nobody has named yet carries its own key as a name. Name the ones you can identify, and delete the other lines.
4. Choose **Commit changes**. GitHub creates the pull request for you.

In the pull request, say how you know each name: a load that heats one sensor and not the others, or a public source with its link. A wrong name is worse than none, so leave out what you cannot support. Three sensors you are sure of make a good profile.

## The file

`Profiles/Mac15,6.json` would describe the model that macOS calls `Mac15,6`. The names below only show the format:

```json
{
  "schemaVersion": 1,
  "modelIdentifier": "Mac15,6",
  "sensors": [
    { "key": "TCMz", "name": "CPU hot spot" }
  ],
  "fans": [
    { "index": 0, "name": "Left fan" },
    { "index": 1, "name": "Right fan" }
  ]
}
```

The tests check that:

- the file is named after its model
- every key has four characters and appears once
- every sensor has a real name, not its key
- there are 64 sensors at most

A profile holds no serial number, user name or path. Please do not add any.
