#!/usr/bin/env python3
"""
Parse MaxMind MMDB files and output JSON lines for Redis loading.

This script reads MaxMind GeoLite2 database files (.mmdb) and outputs
JSON lines that can be processed by the fh-admin Dart backend to load
IP-to-geo mappings into Redis sorted sets.

Usage:
    python3 parse_mmdb.py <database_path> <database_type>

Arguments:
    database_path: Path to the .mmdb file
    database_type: Either 'country' or 'asn'

Output:
    JSON lines to stdout, one per IP network:
    {"start": <int>, "end": <int>, "code": "<string>", "version": <4|6>}

Requirements:
    pip install maxminddb

Example:
    python3 parse_mmdb.py GeoLite2-Country.mmdb country
    python3 parse_mmdb.py GeoLite2-ASN.mmdb asn
"""

import json
import sys
import ipaddress

try:
    import maxminddb
except ImportError:
    print("Error: maxminddb package not installed.", file=sys.stderr)
    print("Install with: pip install maxminddb", file=sys.stderr)
    sys.exit(1)


def ip_to_int(ip):
    """Convert IP address to integer."""
    if isinstance(ip, (ipaddress.IPv4Address, ipaddress.IPv6Address)):
        return int(ip)
    return int(ipaddress.ip_address(str(ip)))


def parse_country_database(db_path):
    """Parse GeoLite2-Country database and yield entries."""
    reader = maxminddb.open_database(db_path)

    try:
        # Iterate over all networks in the database
        for network, data in reader:
            # Skip entries without country data
            if not data:
                continue

            # Try to get country code from different locations in the data
            country_code = None
            if 'country' in data and 'iso_code' in data['country']:
                country_code = data['country']['iso_code']
            elif 'registered_country' in data and 'iso_code' in data['registered_country']:
                country_code = data['registered_country']['iso_code']

            if not country_code:
                continue

            # Get network range
            start_ip = network.network_address
            end_ip = network.broadcast_address

            yield {
                'start': ip_to_int(start_ip),
                'end': ip_to_int(end_ip),
                'code': country_code,
                'version': 4 if network.version == 4 else 6
            }
    finally:
        reader.close()


def parse_asn_database(db_path):
    """Parse GeoLite2-ASN database and yield entries."""
    reader = maxminddb.open_database(db_path)

    try:
        for network, data in reader:
            if not data:
                continue

            # Get ASN
            asn = data.get('autonomous_system_number')
            if not asn:
                continue

            # Get network range
            start_ip = network.network_address
            end_ip = network.broadcast_address

            yield {
                'start': ip_to_int(start_ip),
                'end': ip_to_int(end_ip),
                'code': f"AS{asn}",
                'version': 4 if network.version == 4 else 6
            }
    finally:
        reader.close()


def main():
    if len(sys.argv) != 3:
        print("Usage: python3 parse_mmdb.py <database_path> <database_type>", file=sys.stderr)
        print("  database_type: 'country' or 'asn'", file=sys.stderr)
        sys.exit(1)

    db_path = sys.argv[1]
    db_type = sys.argv[2].lower()

    if db_type not in ('country', 'asn'):
        print(f"Error: database_type must be 'country' or 'asn', got '{db_type}'", file=sys.stderr)
        sys.exit(1)

    # Select parser based on database type
    if db_type == 'country':
        parser = parse_country_database
    else:
        parser = parse_asn_database

    # Parse and output JSON lines
    count = 0
    try:
        for entry in parser(db_path):
            print(json.dumps(entry))
            count += 1
    except Exception as e:
        print(f"Error parsing database: {e}", file=sys.stderr)
        sys.exit(1)

    print(f"Parsed {count} entries from {db_type} database", file=sys.stderr)


if __name__ == '__main__':
    main()
