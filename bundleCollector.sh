#!/bin/bash

# Configuration
OUTPUT_FILE="combined_output.txt"
SCRIPT_NAME=$(basename "$0")

# Array of paths, directories, or patterns to exclude (relative to '.')
# You can use wildcards (*) like "./node_modules*" or specific files like "./secret.txt"
EXCLUDE_PATTERNS=(
    "./.git*"
    "./node_modules*"
    "./build*"
    "./.build*"
    "./.vscode*"
    "./dist*"
    "./*.log"
)

# Remove any existing output file from a previous run
rm -f "$OUTPUT_FILE"

echo "Scanning directory and bundling files..."
file_count=0

# Function to check if a file should be excluded
should_exclude() {
    local file_path="$1"
    
    # Always automatically exclude the output file and script itself
    if [[ "$file_path" == "./$OUTPUT_FILE" || "$file_path" == "./$SCRIPT_NAME" ]]; then
        return 0 # True (exclude)
    fi

    # Check against user-defined exclude patterns
    for pattern in "${EXCLUDE_PATTERNS[@]}"; do
        if [[ "$file_path" == $pattern || "$file_path" == "$pattern"/* ]]; then
            return 0 # True (exclude)
        fi
    done

    return 1 # False (do not exclude)
}

# Find all files and sort them alphabetically
find . -type f | sort | while IFS= read -r file; do
    # Skip if matched by exclusion rules
    if should_exclude "$file"; then
        continue
    fi
    
    # Remove leading './' for clean relative paths
    rel_path="${file#./}"
    
    # Write header
    echo "# $rel_path" >> "$OUTPUT_FILE"
    echo "" >> "$OUTPUT_FILE"
    
    # Append file contents
    cat "$file" >> "$OUTPUT_FILE"
    
    # Add separator
    echo "" >> "$OUTPUT_FILE"
    echo "---" >> "$OUTPUT_FILE"
    
    echo "Added: $rel_path"
    ((file_count++))
done

echo -e "\nSuccessfully bundled $file_count files into '$OUTPUT_FILE'!"