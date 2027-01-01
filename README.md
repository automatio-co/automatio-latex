# automatio

A LaTeX package that puts facts and tables from the web in a document, with their sources. You write the question where
the answer belongs, a script asks it, and the answer stays in a file beside the document. So the document compiles
offline, and it says the same thing tomorrow.

The answers come from a large language model at https://automatio.ai that searches the web. It can be wrong: look at the
sources before you print.

```latex
\usepackage{booktabs}
\usepackage{automatio}
...
\automatio[source=footnote]{When did Donald Knuth receive the Turing Award, and for what? One sentence.}

\automatiotable{element; symbol; boiling point in K}{The noble gases from helium to radon, lightest first}
```

```sh
pdflatex paper
texlua automatio.lua paper
pdflatex paper
```

The documentation, `automatio-doc.pdf`, shows what comes out. It is in the archive of each
[release](https://github.com/automatio-co/automatio-latex/releases).

## Installation

Put `automatio.sty` and `automatio.lua` beside your document, or the first in a folder of your TeX tree. The script needs
`texlua`, which comes with TeX Live and MiKTeX, and `curl`.

It also needs an API key from https://automatio.ai (Integrations, API keys, with agent runs switched on) in the file
`automatio-key.txt` in your home folder, or in the environment variable `AUTOMATIO_API_KEY`. An account is free to start
with 1,000 credits and no card; paid plans start at $18 a month. Each new question uses credits: the two above cost 144.

Who only compiles your document needs none of this, the file `paper.ama` with the answers is enough.

## Tested, and not

Tested on Linux with pdfLaTeX, XeLaTeX and LuaLaTeX of TeX Live 2022 and 2026. The script is also tested on Windows and
macOS, with the texlua of TeX Live. Not tested: MiKTeX.

## Licence

Copyright 2027 Automatio. This work may be distributed and/or modified under the conditions of the LaTeX Project Public
License, either version 1.3c of this license or (at your option) any later version. The latest version of this license is in
https://www.latex-project.org/lppl.txt. This work has the LPPL maintenance status "maintained". The Current Maintainer of
this work is Automatio, support@automatio.ai.

This package is made by Automatio, the company behind automatio.ai, and it was written with the help of an AI coding tool.
