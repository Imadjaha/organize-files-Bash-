# Organize Files

A simple yet powerful Bash utility to bring order to your cluttered directories. With just a few commands, you can sort files into purpose-based folders like **Images**, **Documents**, **Videos**, and more. It’s smart, flexible, and even lets you undo changes if needed.

---

##  Features

- **Smart Sorting**: Automatically maps file extensions to appropriate folders.
- **Recursion**: Use `--recursive` to include subfolders.
- **Dry-Run Mode**: Preview changes without making them (`--dry-run`).
- **Undo Support**: Revert a run using the log file (`--undo <logfile>`).
- **Hidden File Handling**: Skips hidden files by default (use `--include-hidden` to include them).
- **Portable**: Works seamlessly on Linux and macOS.
- **Collision Handling**: Resolves name conflicts by appending `(1)`, `(2)`, etc.
- **Safety First**: Automatically avoids moving files into their own destination folder.

---



##  Usage

Here’s how you can use the tool:

```bash
./organize-files.sh [-s SRC] [-d DEST] [-r] [--dry-run] [--log LOGFILE]
./organize-files.sh --undo LOGFILE
./organize-files.sh --help
./organize-files.sh --version
```

### Options:
- `-s SRC`: Specify the source directory (default: current directory).
- `-d DEST`: Specify the destination directory (default: organizes in place).
- `-r, --recursive`: Include subfolders in the operation.
- `--dry-run`: Preview changes without making them.
- `--log LOGFILE`: Save a log of all file moves.
- `--undo LOGFILE`: Undo a previous run using its log file.
- `--include-hidden`: Include hidden files in the operation.
- `--help`: Display help information.
- `--version`: Show the tool version.

---

##  Examples

Here are some common use cases:

- Organize the current directory and its subfolders:
  ```bash
  ./organize-files.sh -r
  ```

- Sort files from `~/Downloads` into `~/Downloads/Sorted`:
  ```bash
  ./organize-files.sh -s ~/Downloads -d ~/Downloads/Sorted -r
  ```

- Preview changes without making them:
  ```bash
  ./organize-files.sh --dry-run -r
  ```

- Undo a previous run:
  ```bash
  ./organize-files.sh --undo organize_moves_20250810_123000.log
  ```

---

##  Notes

- **Name Collisions**: If a file with the same name already exists, the tool appends `(1)`, `(2)`, etc., to avoid overwriting.
- **Hidden Files**: Hidden files are skipped unless you explicitly include them with `--include-hidden`.
- **Destination Inside Source**: If the destination folder is inside the source folder, the tool automatically prunes it to avoid infinite loops.

---

##  Portability

This script is designed to work on both Linux and macOS. It uses a portable `abspath()` function that tries the following methods in order:
1. `realpath`
2. Python
3. Perl
4. A fallback method

Tested on:
- **Ubuntu 22.04+**
- **macOS 13+**

---

Organize your files effortlessly and reclaim your digital space!