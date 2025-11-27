#!/bin/bash

# ============================================================================
# ICS File Combiner Script
# ============================================================================
# This script combines multiple ICS (calendar) files into a single file.
# It extracts all events and timezone information from the input files
# and merges them together with a proper calendar structure.
#
# Usage: ./combine_ics.sh output.ics input1.ics input2.ics input3.ics ...
#        First argument: name of the output file you want to create
#        Remaining arguments: all the ICS files you want to combine
#
# Example: ./combine_ics.sh merged_calendar.ics work.ics personal.ics
# ============================================================================

# Check if user provided at least 2 arguments (output file + at least 1 input file)
if [ $# -lt 2 ]; then
    echo "Usage: $0 output.ics input1.ics [input2.ics ...]"
    exit 1
fi

# Store the output filename and shift to get the input files
output_file="$1"
shift
input_files="$@"

# Create temporary files to store different parts of the calendar
# These will be deleted at the end
tmp_file=$(mktemp)          # Stores the header (BEGIN, PRODID, VERSION)
timezones_file=$(mktemp)    # Stores all VTIMEZONE blocks
events_file=$(mktemp)       # Stores all VEVENT blocks

# Flag to track if we've written the header yet (only write it once)
header_written=false

echo '' > "$output_file"

# Loop through each input ICS file
for ics_file in $input_files; do
    # Check if the file exists
    if [ ! -f "$ics_file" ]; then
        echo "Warning: File $ics_file not found, skipping..."
        continue
    fi
    
    echo "Processing $ics_file..."
    
    # ========================================================================
    # Step 1: Write the calendar header (only once from the first file)
    # ========================================================================
    # Every ICS file needs BEGIN:VCALENDAR, PRODID, and VERSION at the top
    if [ "$header_written" = false ]; then
        echo "BEGIN:VCALENDAR" > "$tmp_file"
        echo "PRODID:-//Metabolic Collective//Merge ICS Files Version 1.0//EN" >> "$tmp_file"
        while IFS= read -r line; do
            # Trim leading/trailing whitespace for comparison
            trimmed=$(echo "$line" | xargs)
            if [[ "$trimmed" =~ ^VERSION: ]]; then
                # Write the VERSION line without leading spaces
                echo "$trimmed" >> "$tmp_file"
            fi
        done < "$ics_file"
        header_written=true
    fi
    
    # ========================================================================
    # Step 2: Extract all VTIMEZONE blocks
    # ========================================================================
    # Timezone blocks define time zones (like America/New_York)
    # Events reference these by TZID
    in_timezone=false
    while IFS= read -r line; do
        trimmed=$(echo "$line" | xargs)
        # When we find BEGIN:VTIMEZONE, start capturing lines
        if [[ "$trimmed" =~ ^BEGIN:VTIMEZONE ]]; then
            in_timezone=true
        fi
        # If we're inside a timezone block, save this line
        if [ "$in_timezone" = true ] && [[ -n "$trimmed" ]]; then
            printf '%s' "$line" >> "$timezones_file"
        fi
        # When we find END:VTIMEZONE, stop capturing
        if [[ "$trimmed" =~ ^END:VTIMEZONE ]]; then
            in_timezone=false
        fi
    done < "$ics_file"
    
    # ========================================================================
    # Step 3: Extract all VEVENT blocks
    # ========================================================================
    # Event blocks contain the actual calendar events (meetings, appointments, etc.)
    in_event=false
    while IFS= read -r line; do
        trimmed=$(echo "$line" | xargs)
        # When we find BEGIN:VEVENT, start capturing lines
        if [[ "$trimmed" =~ ^BEGIN:VEVENT ]]; then
            in_event=true
        fi
        # If we're inside an event block, save this line
        if [ "$in_event" = true ] && [[ -n "$trimmed" ]]; then
            printf '%s' "$line" >> "$events_file"
        fi
        # When we find END:VEVENT, stop capturing
        if [[ "$trimmed" =~ ^END:VEVENT ]]; then
            in_event=false
        fi
    done < "$ics_file"
done

# ============================================================================
# Step 4: Combine all parts into the final output file
# ============================================================================
# Put everything together in the correct order:
# 1. Header (BEGIN:VCALENDAR, PRODID, VERSION)
# 2. All timezone definitions
# 3. All events
# 4. Footer (END:VCALENDAR)

cat "$tmp_file" > "$output_file"        # Write header
cat "$timezones_file" >> "$output_file" # Add all timezones
cat "$events_file" >> "$output_file"    # Add all events
printf '%s\r\n' "END:VCALENDAR" >> "$output_file" # Write footer

# Convert Unix line endings (LF) to Windows line endings (CRLF)
# ICS files require CRLF line endings per RFC 5545
if command -v unix2dos &> /dev/null; then
    unix2dos "$output_file" 2>/dev/null
elif command -v sed &> /dev/null; then
    sed -i ".bak" 's/$/' "$output_file"
else
    # Fallback: use perl if available
    perl -pi -e 's/\n/\r\n/' "$output_file" 2>/dev/null || true
fi

# Clean up temporary files (we don't need them anymore)
rm "$tmp_file" "$timezones_file" "$events_file"

# Ensure we have the right line endings and no leading spaces on the lines.
awk 'NF' "$output_file"
sed -i ".bak" 's/^ *//g' "$output_file"

# Print success message
echo "Combined ICS file created: $output_file"
echo "Total lines: $(wc -l < "$output_file")"