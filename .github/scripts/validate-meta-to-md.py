#!/usr/bin/env python3
import copy
import subprocess
import sys
import tempfile
from pathlib import Path

import jsonschema
import requests
import yaml


CONVERTER_VERSION = "0.0.3"
SCHEMA_BASE_URL = (
    "https://raw.githubusercontent.com/mskcc-omics-workflows/yaml_to_md/"
    f"{CONVERTER_VERSION}/nextflow_schema"
)


def normalize_subworkflow_components(metadata):
    if not isinstance(metadata, dict):
        return metadata

    components = metadata.get("components")
    if not isinstance(components, list):
        return metadata

    normalized = copy.deepcopy(metadata)
    normalized_components = []
    for component in components:
        if isinstance(component, dict) and len(component) == 1:
            name, details = next(iter(component.items()))
            if isinstance(details, dict) and isinstance(details.get("git_remote"), str):
                normalized_components.append(name)
                continue
        normalized_components.append(component)

    normalized["components"] = normalized_components
    return normalized


def main() -> int:
    converter = Path(sys.argv[1]).resolve()
    root = Path.cwd()
    failures = 0
    converted = 0

    with tempfile.TemporaryDirectory() as temp_dir:
        for kind, extra_args in (
            ("modules", []),
            ("subworkflows", ["--subworkflows"]),
        ):
            schema_url = f"{SCHEMA_BASE_URL}/{kind}/meta-schema.json"
            response = requests.get(schema_url, timeout=30)
            response.raise_for_status()
            validator = jsonschema.Draft7Validator(response.json())
            metadata_files = sorted((root / kind).rglob("meta.yml"))

            for index, metadata_path in enumerate(metadata_files):
                relative_path = metadata_path.relative_to(root)
                try:
                    metadata = yaml.safe_load(metadata_path.read_text())
                except yaml.YAMLError as error:
                    print(f"{relative_path}: invalid YAML: {error}", file=sys.stderr)
                    failures += 1
                    continue

                conversion_metadata = (
                    normalize_subworkflow_components(metadata)
                    if kind == "subworkflows"
                    else metadata
                )

                errors = sorted(
                    validator.iter_errors(conversion_metadata),
                    key=lambda error: tuple(str(part) for part in error.absolute_path),
                )
                if errors:
                    for error in errors:
                        location = ".".join(map(str, error.absolute_path)) or "<root>"
                        print(
                            f"{relative_path}: {location}: {error.message}",
                            file=sys.stderr,
                        )
                    failures += 1
                    continue

                output_path = Path(temp_dir) / f"{kind}-{index}.md"
                conversion_path = metadata_path
                if kind == "subworkflows" and conversion_metadata != metadata:
                    conversion_path = Path(temp_dir) / f"{kind}-{index}.yml"
                    conversion_path.write_text(
                        yaml.safe_dump(conversion_metadata, sort_keys=False)
                    )
                command = [
                    sys.executable,
                    str(converter),
                    "all",
                    "--yaml-file",
                    str(conversion_path),
                    "--output-file",
                    str(output_path),
                    "--schema-url",
                    schema_url,
                    *extra_args,
                ]
                result = subprocess.run(command, check=False)
                if result.returncode:
                    print(f"{relative_path}: converter failed", file=sys.stderr)
                    failures += 1
                elif not output_path.is_file() or output_path.stat().st_size == 0:
                    print(f"{relative_path}: converter produced no Markdown", file=sys.stderr)
                    failures += 1
                else:
                    converted += 1

    print(f"Converted {converted} metadata files; {failures} failure(s).")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
