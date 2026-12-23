# Notes for coding agents

- The tool is `thread_user_prompts.sh`; tests are `tests/test.sh`. Run the tests and `shellcheck thread_user_prompts.sh tests/test.sh` after changes.
- Dependencies are bash and jq only. Keep it working with bash 3.2.
- No network access, no files written outside a temporary directory.
- Fixtures are invented. Never copy lines from a real transcript into the repository.
- Keep the usage text and README.md in step with behaviour.
