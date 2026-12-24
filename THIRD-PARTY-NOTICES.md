# Third-party notices

The files in this repository are licensed under Apache-2.0 WITH LLVM-exception (see [`LICENSE`](LICENSE)),
except for the third-party material named here, which keeps its own licence. One file adapts code from a
third party. Its notice is reproduced below in full, because its licence requires the notice to travel with
the code.

## `Services/CWinINetHttpService.mqh`

Adapted from `WinINet.mqh` v1.7 by Geraked, under the MIT License.

- Upstream file: https://github.com/geraked/metatrader5/blob/master/Include/WinINet.mqh
- Upstream licence: https://github.com/geraked/metatrader5/blob/master/LICENSE
- Upstream copyright line: Copyright (c) 2023-2024 Geraked
- What `LICENSE` covers here: this repository's changes to the file (the adaptation), not the upstream code.
  The file's own header names the upstream author and points to this notice.

The upstream licence text, as published at the address above (read on 2026-12-22 at upstream commit
`d3eb29c382acf715727d5cd6a0414151e821fc2d`):

```
MIT License

Copyright (c) 2023-2024 Geraked

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The header of the upstream `WinINet.mqh` itself reads `Copyright 2023-2025, Geraked`; the licence file
above is the notice the MIT licence asks to be included.
