# Check `ztk image write` on a real machine

**State: not run yet.** No person has done these steps on a real disk. The tests of `src/platform/udisks.zig` use a fake bus and a file as the disk. The output below comes from the text in the code, and the parts in capitals are different on each machine. Write the result in the table at the end.

This check needs a Linux machine with a desktop session, udisks2 2.8.0 or later, `cryptsetup`, `dmsetup`, and one SPARE USB stick.

> [!WARNING]
> The steps erase the whole stick. Use a stick with no file that you need. A wrong device name in a `sudo` command below can erase the system disk of the machine.

## Before the first step

1. Make a backup of the machine, or use a machine with no data that you need.
2. Take out each other USB disk and SD card.
3. With the stick out, list the disks. Write down each name. These disks are never the stick:

   ```sh
   lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINTS
   ```

4. Put the stick in and run the same command. The stick is the one new disk. Check its size and its model, and that `TRAN` is `usb`. Stop when more than one disk is new, or when a mount point of the new disk is `/`, `/boot`, `/home`, or `[SWAP]`.
5. Set the name in the shell, with the name of the stick in place of `sdX`. Each command below uses `$STICK`:

   ```sh
   STICK=/dev/sdX
   lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINTS "$STICK"
   ```

6. Do step 5 again each time that the stick was out or that you open a new shell. The name can change.
7. Make a test image of 64 MiB: random bytes with the signature of a master boot record. It does not touch the stick:

   ```sh
   head -c 67108864 /dev/urandom > /tmp/test.img
   printf '\125\252' | dd of=/tmp/test.img bs=1 seek=510 conv=notrunc
   sha256sum /tmp/test.img
   ```

Do not use `--yes` in this check. Read the question each time, and type `yes` only when it names the stick with its size and its model.

## 1. The list

```console
$ ztk image list
/dev/sdX  SIZE GiB  VENDOR MODEL
```

The list has the stick and no disk of the system. Stop when it has a disk of the system.

## 2. A file that is not an image

```console
$ ztk image write /etc/hostname "$STICK"
ztk image: /etc/hostname: not a disk image: it has no signature of a master boot record (55 AA at byte 510)
```

## 3. A stick that is mounted elsewhere

This step makes one partition with a file system on the stick, which erases it. Unmount the stick first when the desktop mounted it:

```sh
sudo umount "$STICK"?*
echo 'type=c' | sudo sfdisk "$STICK"
sudo mkfs.vfat -n SPARE "${STICK}1"
sudo mkdir -p /srv/ztk-check
sudo mount "${STICK}1" /srv/ztk-check
```

```console
$ ztk image write /tmp/test.img "$STICK"
ztk image: /srv/ztk-check: a file system of the disk is mounted there: unmount it first
$ echo $?
1
```

```sh
sudo umount /srv/ztk-check
sudo rmdir /srv/ztk-check
```

## 4. A stick with active swap

```sh
sudo mkswap "${STICK}1"
sudo swapon "${STICK}1"
```

```console
$ ztk image write /tmp/test.img "$STICK"
ztk image: /dev/sdX1: it is active swap space
```

```sh
sudo swapoff "${STICK}1"
```

## 5. A stick with an unlocked encrypted partition

`cryptsetup` asks for `YES` and for a new password. Check the device name in its question.

```sh
sudo cryptsetup luksFormat "${STICK}1"
sudo cryptsetup open "${STICK}1" ztk-check
```

```console
$ ztk image write /tmp/test.img "$STICK"
ztk image: /dev/sdX1: it is an unlocked encrypted device: lock it first
```

```sh
sudo cryptsetup close ztk-check
```

## 6. A stick that is busy in another way

A device-mapper device on the stick holds it, and udisks2 has no property for that. The open with `O_EXCL` must fail. This is the fault of ztk#2446. `dmsetup create` writes no byte to the stick.

```sh
sudo dmsetup create ztk-hold --table "0 2048 linear $STICK 0"
sudo sha256sum "/dev/mapper/ztk-hold"
```

Type `yes` at the question:

```console
$ ztk image write /tmp/test.img "$STICK"
ztk image: write /tmp/test.img (64 MiB) to /dev/sdX: VENDOR MODEL, SIZE GiB
  on it now: /dev/sdX1  SIZE GiB  (no label)
This erases each file on /dev/sdX. Type yes to write: yes
ztk image: nothing written: udisks2 refused /dev/sdX (it is busy, or polkit gave no right): ERROR NAME: ERROR TEXT
$ echo $?
1
```

Copy the error name and the error text into the result. The two SHA-256 must be equal:

```sh
sudo sha256sum "/dev/mapper/ztk-hold"
sudo dmsetup remove ztk-hold
```

## 7. A stick that goes away during the question

Start the write, and take the stick out before you type `yes`:

```console
ztk image: nothing written: /dev/sdX: udisks2 knows no such device
```

Put the stick in, and set `STICK` again with step 5 of "Before the first step".

## 8. A normal write

```console
$ ztk image write /tmp/test.img "$STICK"
ztk image: write /tmp/test.img (64 MiB) to /dev/sdX: VENDOR MODEL, SIZE GiB
  on it now: /dev/sdX1  SIZE GiB  (no label)
This erases each file on /dev/sdX. Type yes to write: yes
ztk image: write 100%
ztk image: check 100%
ztk image: read back and checked: SHA-256 HASH
ztk image: /dev/sdX is written and powered off: take the card out
$ echo $?
0
```

HASH is the one of `sha256sum /tmp/test.img`. The desktop can ask for the password of an administrator. When the drive has no power off, the last line is `ztk image: /dev/sdX is written and synced: eject it before you take the card out`.

After the power off, `lsblk` does not list the stick.

## 9. A second check of the bytes

Take the stick out, put it in again, and set `STICK` again. This command only reads:

```sh
sudo head -c 67108864 "$STICK" | sha256sum
```

It gives HASH again.

## The result

| Step | Result |
|---|---|
| Machine, distribution, and version of udisks2 (`udisksctl status` and the package) | not run |
| 1. The list | not run |
| 2. Not an image | not run |
| 3. Mounted elsewhere | not run |
| 4. Active swap | not run |
| 5. Encrypted | not run |
| 6. Busy, with the error name and text | not run |
| 7. Taken out | not run |
| 8. Normal write | not run |
| 9. Second check | not run |
