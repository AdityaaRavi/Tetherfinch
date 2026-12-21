# Tetherfinch contribution workflow

- Use `develop` as the base for features, bug fixes, tests and documentation. Push work there or open a pull request targeting `develop`.
- Reserve `main` for the live release. Only promote changes from `develop` when a release is requested. Keep the released app sources on `main` aligned with the latest published release tag.
- Run the checks in [the developer guide](docs/development.md) before a release. Close older Tetherfinch hosts before hardware tests and close each test instance afterward.
