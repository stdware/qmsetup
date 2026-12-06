# About qmcorecmd

`qmcorecmd` is a small C++ executable that does the things a CMake script either cannot do or would do badly. It is built once, installed with qmsetup, and called by the `qm_*` functions. Nothing stops you calling it yourself, and this document is what to read if you do.

It has six subcommands under two headings.

| Filesystem | |
|---|---|
| `copy` | Copy files or directories if different |
| `rmdir` | Remove empty directories recursively |
| `touch` | Update file timestamp |

| Buildsystem | |
|---|---|
| `configure` | Generate a configuration header |
| `incsync` | Reorganise the headers of an include directory |
| `deploy` | Resolve and deploy a binary's shared library dependencies |

Every subcommand takes `-h` for its own help and `-V` to say what it is doing. Without `-V` they say nothing at all when they succeed. A command line it cannot make sense of is refused with a non-zero exit and a message.

An argument may sit anywhere among the options. `qmcorecmd copy -V a b`, `qmcorecmd copy a -V b` and `qmcorecmd copy a b -V` are the same command line.

**The messages of `-V` are for reading, not for parsing.** Their wording may change in any release. A program that reads what `incsync` or `deploy` did uses `--list` instead, whose format is stable:

| `--list <mode>` | Each line |
|---|---|
| `source` | The absolute path of a source file |
| `target` | The absolute path of its target |
| `mapping` | The source and the target, separated by a tab |

Each line ends with `\n` on every platform, the separator is `/`, and the encoding is UTF-8. With `--list`, stdout carries the listing only, and the messages of `-V` go to stderr. `--list` does not imply `-n`: the command still writes, and `-n --list` lists without writing. A dry run without `--list` implies `-V`, and with `--list` the listing takes the place of the report.

---

## copy

```
qmcorecmd copy [options] <src>... <dest>
```

Copies files and directories into `<dest>`, which is made if it is not there. Several sources may be named, and all of them land in the one destination.

| Option | |
|---|---|
| `-e, --exclude <regex>` | Leave out anything whose path matches. May be given more than once |
| `-f, --force` | Overwrite whatever is there, without comparing |
| `-V, --verbose` | Name each thing copied |

**A trailing separator is the one thing that changes the meaning of a source.** Without it the directory is copied as itself, with it the contents are copied and the directory is not:

```sh
qmcorecmd copy assets out    # out/assets/one.txt
qmcorecmd copy assets/ out   # out/one.txt
```

Nesting is kept however deep it goes. An existing file is overwritten only when the source is the newer of the two, which is what "if different" means, and `-f` skips that comparison. Copying the same tree twice is not an error and the second run does nothing. A file that would be copied over itself is passed over rather than refused, which is what lets a deployment name binaries that are already where they belong.

Each copy is given the timestamps of what it was copied from, so the comparison holds on the run after.

`-e` is matched against the path rather than the file name, so a pattern naming a directory keeps everything under it out.

## rmdir

```
qmcorecmd rmdir [options] <dir>...
```

Removes empty directories, and the directories that are left empty by removing them, as far up as each named directory. A branch is kept as far up as the first thing in it that is not a directory.

CMake's `install(DIRECTORY ...)` creates every directory it walks whether or not anything was installed into it. This is what clears them out afterwards.

A name that is not a directory, or is not there at all, is passed over rather than refused, so a build script can name a directory it is not sure about.

## touch

```
qmcorecmd touch [options] <file> [<ref file>]
```

Sets the timestamps of `<file>`, to now, or to those of `<ref file>` if one is named. The content is not touched.

Windows has no such command of its own, which is why this exists. Only the part of the Unix `touch` that a build needs is implemented: it will not create a file that is not there, and a directory is refused rather than touched.

With `-V` it reports the three times it set. On Windows the third is the creation time and elsewhere it is the status change time, which is not settable, so it is read back rather than written.

## configure

```
qmcorecmd configure [options] <output file>
```

Writes a header of `#define` lines, guarded, with a hash of what went into it.

| Option | |
|---|---|
| `-D, --define <expr>` | A definition. `<key>`, `<key>=<value>` or `%<raw>` |
| `-p, --project <name>` | Put a project name in front of the include guard |
| `-w, --warning [<file>]` | Write a do-not-edit notice at the top, from `<file>` if given |
| `-f, --force` | Leave the hash out and write every time |
| `-n, --dry-run` | Print what would be written and write nothing |

The three spellings of a definition:

```sh
qmcorecmd configure -D FEATURE_ONE -D ANSWER=42 -D '%#include <stddef.h>' config.h
```

A bare key becomes `#define FEATURE_ONE`. A key and a value become `#define ANSWER 42`, and everything after the first `=` is the value, so `-D A=b=c` gives `#define A b=c`. A `%` in front means the rest of the line is written through as it stands, which is how anything that is not a `#define` gets in, a blank line included. Raw lines keep their place among the definitions.

Definitions keep the order they were given. Naming a key twice keeps the first position and takes the last value.

The include guard is built from the file name, upper cased, with anything that cannot be in an identifier replaced by an underscore and a leading underscore added if it would otherwise start with a digit. `-p` puts a project name in front of it. The path is not part of it, only the name.

`-w` on its own writes a standard do-not-edit notice as a comment at the top. Given a file, the lines of that file are used instead, each as a comment, with blank ones dropped. A file that is not there falls back to the standard text rather than being refused. Without `-w` there is no notice at all.

**The hash is the point of the command.** A SHA-256 of the definitions is written into the header, and a second run over the same definitions reads it back, finds nothing changed and leaves the file alone. Nothing that includes the header rebuilds. `-f` writes without the hash and so writes every time.

## incsync

```
qmcorecmd incsync [options] <src> <dest>
```

Builds an include directory out of a source tree. Headers are found wherever they are under `<src>` and gathered into `<dest>`, flattened, so that `#include <foo.h>` works whatever subdirectory `foo.h` really lives in.

| Option | |
|---|---|
| `-i, --include <regex> <subdir>` | Put what matches into a subdirectory. May be repeated |
| `-e, --exclude <regex>` | Leave out anything that matches |
| `-s, --standard` | Send the private headers to `private/` |
| `--not-all` | Drop whatever no pattern claimed |
| `-c, --copy` | Copy the headers instead of pointing at them |
| `-n, --dry-run` | Print what would happen |
| `-f, --force` | Clear the destination first |
| `--list <mode>` | Print each header and its target, see above |

**By default nothing is copied.** What lands in `<dest>` is a one line stub holding a relative `#include` of the real header, with forward slashes whatever the platform. Editing the header in its own directory is then the only place it is edited, and the include directory never goes stale. `-c` copies instead, which is what an install wants.

`.h`, `.hpp`, `.hh` and `.hxx` are taken, ignoring case. Anything else is left where it is.

`-i` takes two arguments, a pattern and the subdirectory that what matches it goes into, and may be given once for each subdirectory wanted. `-s` is shorthand for the public and private convention, sending a header whose name ends in `_p` to `private/`.

`--not-all` drops whatever no pattern claimed, rather than putting it at the top level. Note what that means alongside `-s` and nothing else: the private headers are claimed and the public ones are not, so `-s --not-all` gives an include directory holding `private/` and nothing besides.

Timestamps decide whether to write, so running it again does nothing. Without `-f` whatever was already in the destination stays, which is what `qm_sync_include` relies on when it decides not to run the command at all.

`--list` names every header that the reorganization maps, whether or not its target is up to date. `qm_sync_include` installs the headers from `-n --list mapping`.

## deploy

```
qmcorecmd deploy [options] <file>...
```

Works out what shared libraries the named binaries need, finds them, and copies them into one directory. The named binaries themselves are not moved.

| Option | |
|---|---|
| `-c, --copy <src> <dir>` | Also deploy `<src>`, into `<dir>` |
| `-o, --out <dir>` | Where the dependencies go. The current directory by default |
| `-L, --linkdir <dir>` | Add a library search directory. May be repeated. On Linux, explicit directories take precedence over loader resolution |
| `-e, --exclude <regex>` | Do not deploy anything matching, nor go on through it |
| `-s, --standard` | Leave the C and C++ runtime and the system libraries alone |
| `-n, --dry-run` | Print what was resolved and copy nothing |
| `-f, --force` | Overwrite what is already in the output directory |
| `--list <mode>` | Print each file deployed and its target, see above |

How a dependency is discovered is not the same anywhere. Windows reads the import table of the PE file. macOS asks `otool`. Linux asks `patchelf` for the binary's own `DT_NEEDED` and `ldd` for what those names resolve to, which is why it is the direct dependencies that are followed rather than the flattened list a loader would report.

On Linux, each dependency name is resolved first against the explicit `-L` directories in command line order, then against the paths reported by `ldd`. The directories of the named binaries and the output directory provide fallback search paths. On macOS, the binary's rpaths take precedence over the additional search directories. Windows searches the directories of the named binaries, the `-L` directories in command line order, and the output directory.

**`-c` is for what nothing links.** A plugin is loaded by name at runtime, so no amount of following the dependency graph arrives at it. Naming it with `-c` brings it along, and brings along whatever it needs, which is often a library nothing else asked for. It takes two arguments, the plugin and where to put it, and may be given as many times as there are plugins.

`-e` cuts a subtree out rather than only skipping one file. An excluded library is never opened, so what only it asked for is never found either.

**On Unix the copies are rewritten.** A library that has moved cannot find its neighbours by the path it was built with, so every binary that was named and every plugin that was copied has its rpath rewritten to point where the libraries went. The binaries in the output directory no longer name the machine they were built on. Windows has nothing of the sort and needs none.

`-s` leaves out what every machine already has. On Windows nothing under the system directories is ever deployed whether or not `-s` was given, and `-s` additionally drops the MSVC runtime. On Unix nothing is filtered until `-s` says so, and a deployment without it drags the C library along. On Linux `-s` leaves out the libraries that have to match the machine: glibc and the dynamic loader, the GCC runtime, the libraries of the graphics driver such as libGL, libEGL and libvulkan, the client libraries of X11, xcb, Wayland and the sound servers, fontconfig, FreeType and GLib. These libraries are recognized by file name rather than by directory, because `/usr/lib` also holds the libraries of the package manager, such as a Qt or an OpenSSL of the distribution, which are deployed. On macOS `-s` leaves out libc++ and libSystem.

All dependencies with the same file name must refer to a single compatible library because the deployment places them in one directory. If different binaries resolve the same dependency name to different files, the caller must specify the intended library directory with `-L` on Linux. If several explicit directories contain that name, the first directory takes precedence. The caller is responsible for ensuring that the selected library is compatible with every dependent binary.

`--list` names the files of `-c`, then the dependencies in the order of the resolution, whether or not their targets are up to date. The target of each is its directory and its file name. On Linux a library reached through a symbolic link is listed under the name of the link, and the file that the link names is copied beside it without an entry of its own. A binary that already lies in the output directory is listed with itself as the target and is not copied.

### An example

A program installed beside a framework, of which the framework's plugins are loaded by name:

```sh
qmcorecmd deploy myapp/bin/app myapp/bin/core.dll \
    -c thirdparty/lib/audio/plugins/audioplugin.dll myapp/lib/audio/plugins \
    -L thirdparty/bin \
    -o myapp/bin \
    -s
```

`app` and `core` stay where they are. What they need is found through `-L` and copied into `myapp/bin`. `audioplugin` is copied to where `-c` says, and the library it alone needs is found and copied into `myapp/bin` with the rest.
