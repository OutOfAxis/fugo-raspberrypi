# fugo-raspberrypi

The Fugo image for Raspberry Pi, and its entry in Raspberry Pi Imager.

- The image is the `fugo-raspberry.zip` file attached to each [release](https://github.com/OutOfAxis/fugo-raspberrypi/releases).
- `os-sublist.json` is the "Fugo One" entry that Raspberry Pi Imager shows under **Freemium and paid-for OS > Digital signage OS**. Raspberry Pi keeps its own copy of this file in [its catalogue](https://downloads.raspberrypi.com/os_list_imagingutility_v4.json), and that copy changes some time after `main` does.
- `fugo-icon.png` is the 40×40 icon that the entry links to.

## Release a new image

1. Publish the release with `fugo-raspberry.zip` attached.
2. In `os-sublist.json`, set `url` to the new release, `release_date` to its date, and the two sizes and two hashes to the values of the new file:

   ```bash
   URL=https://github.com/OutOfAxis/fugo-raspberrypi/releases/download/<tag>/fugo-raspberry.zip
   curl -sL "$URL" -o fugo-raspberry.zip
   wc -c < fugo-raspberry.zip
   shasum -a 256 fugo-raspberry.zip
   funzip < fugo-raspberry.zip | wc -c
   funzip < fugo-raspberry.zip | shasum -a 256
   ```

   The four results are `image_download_size`, `image_download_sha256`, `extract_size` and `extract_sha256`, in that order. Imager refuses an image whose hash differs from the entry.

3. Open a pull request. The check below downloads the image and fails if any value is wrong.

## The check

`scripts/check-imager-entry.sh` runs in the "Check Imager entry" workflow.

| When | What it checks |
| :- | :- |
| Pull request, push to `main` | The fields are present, the download link returns the declared number of bytes, the icon is a file in this repository, and the image matches both sizes and both hashes. |
| Every Monday, or a manual run | The download and icon links still work, every `devices` tag belongs to a board Imager knows, and Raspberry Pi's catalogue has the same link, sizes and hashes as `os-sublist.json`. |

Run it yourself with `scripts/check-imager-entry.sh`, and add `--full` or `--catalogue` for the two heavier checks.

GitHub turns off the Monday run after 60 days without a commit to this repository. Turn it back on under **Actions > Check Imager entry**.
