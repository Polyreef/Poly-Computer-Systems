# Poly C080 CPU

```text
+--------------------------------------+
|    ____       ___     ___     ___    |
|   / ___|     / _ \   ( _ )   / _ \   |
|  | |     :: | | | |  / _ \  | | | |  |
|  | |___  :: | |_| | | (_) | | |_| |  |
|   \____|     \___/   \___/   \___/   |
|                                      |
|          AN 8-BIT HOBBY CPU          |
+--------------------------------------+
```

This folder contains the [specification](C080.txt), the [header](src/c080.h) and [source](src/c080.c) files for emulation.

## Testing

The [test program](tests/test_c080.c) covers every instruction and the interrupts:

```sh
cc -std=c99 -Wall -Wextra -Wpedantic -Isrc src/c080.c tests/test_c080.c -o test_c080 && ./test_c080
```

## Licence: [`Zlib`](https://opensource.org/license/zlib)

```text
Copyright (c) 2026-2027 Bence Gyula Veress (Polyreef)

This software is provided ‘as-is’, without any express or implied
warranty. In no event will the authors be held liable for any damages
arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not
claim that you wrote the original software. If you use this software
in a product, an acknowledgment in the product documentation would be
appreciated but is not required.

2. Altered source versions must be plainly marked as such, and must not be
misrepresented as being the original software.

3. This notice may not be removed or altered from any source
distribution.
```
