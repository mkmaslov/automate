Instructions for coding agents.

- This repository contains various automation scripts. 
- Most scripts, unless use-case- (OpenWRT) or OS-specific (Windows unattend or MacOS virtualization), should be compatible with Debian (assume latest Debian stable) and Arch Linux. You can assume that all standard commands are available. Try not to rely on installable additional software. If additional software is a must, i.e. when working with Docker, check that it is installed and display an error message stating what is needed otherwise.
- Scripts in "build" can be used to generate scripts in "dist" from scripts in "src". Every time you change a script in "src" or "shared.sh", run the bundler to produce the up-to-date corresponding file in "dist".
- Do NOT run the scripts, unless explicitly requested. The only exception is the bundler script. You may run bash syntax checks without running the scripts.
- do not create git commits or git branches, you can only use git for diffs and status (read-only), do not warn me about unsynced git commits/files
- never suggest user to do debugging or to run commands themselves. The only exception is when the user's feedback is absolutely necessary for resolving the issue.

Coding guidelines:
- all bash scripts should follow a similar formatting style
- approximately 80 char lines (this is a rough target, don't complain about lines with +-5 chars), no extra-short lines, no extra-long lines, exceptions are URLs or code lines that require no line breaks for functionality
- comments where non-straightforward actions are taken
- concise code and comments, do not overexplain, do not overdo
- do not implement parameter checks and variable validation, unless crucial (possible data loss or system break) or explicitly requested
- produce concise minimal code
- do not invent additional use cases. If task is unclear, ask user. Otherwise, implement what is requested, unless the request is seemingly faulty.