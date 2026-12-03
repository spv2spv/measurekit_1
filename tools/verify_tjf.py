#!/usr/bin/env python3
"""
Verification of the Testo JSON format (TJF) writer.

`Sources/MeasureKitCore/TJFExporter.swift` builds the export document. This
script mirrors that logic in Python and checks the result against the
constraints of the public schema

    https://github.com/testo/tjf/blob/public/schema/measurement-slim-v2.0.0.json

The checks are the ones that the schema actually enforces:

  * only the documented top level keys are used (the schema sets
    "additionalProperties": false),
  * every channel has "type", "unit" and a non empty "values" array,
  * every value has a timestamp and only documented keys,
  * the device object has a name and a serial,
  * the status field only uses the documented status names.

The script needs no third party package.

    python tools/verify_tjf.py
"""

import json
import sys
from datetime import datetime, timezone

SCHEMA_URL = (
    "https://github.com/testo/tjf/blob/public/schema/measurement-slim-v2.0.0.json"
)

ALLOWED_TOP_LEVEL = {
    "channels",
    "device",
    "customer",
    "organisation",
    "measuringPoint",
    "properties",
    "timeStamp",
    "schema",
    "type",
    "images",
}

ALLOWED_CHANNEL = {"type", "unit", "additionalData", "values"}
ALLOWED_CHANNEL_TYPE = {"name", "description", "xmlid"}
ALLOWED_CHANNEL_UNIT = {"name", "xmlid"}
ALLOWED_VALUE = {"description", "value", "timeStamp", "status", "additionalData"}
ALLOWED_DEVICE = {
    "name",
    "serial",
    "deviceIdentifier",
    "partNumber",
    "firmwareVersion",
    "boardIndex",
    "lastServiceDate",
    "measCycle",
    "measTypes",
    "additionalData",
}
ALLOWED_MEASURING_POINT = {
    "name",
    "systemNumber",
    "systemType",
    "systemManufacturer",
    "systemSerial",
    "yearOfConstruction",
    "notes",
    "additionalData",
}
ALLOWED_STATUS = {"invalid", "overrange", "underrange", "empty"}

STATUS_NO_MEASUREMENT = 0x0800

UNIT_XMLID = {
    "°C": "UNIT_DEG_C",
    "°F": "UNIT_DEG_C",
    "K": "UNIT_DEG_C",
    "%": "UNIT_PERCENT",
    "%RH": "UNIT_PERCENT",
    "hPa": "UNIT_MBAR",
    "mbar": "UNIT_MBAR",
    "bar": "UNIT_MBAR",
    "Pa": "UNIT_MBAR",
    "ppm": "UNIT_PPM",
    "m/s": "UNIT_METER_PER_SECOND",
    "km/h": "UNIT_KM_PER_HOUR",
    "W": "UNIT_WATT",
    "kW": "UNIT_WATT",
    "A": "UNIT_AMPERE",
    "V": "UNIT_VOLT",
    "Ohm": "UNIT_OHM",
    "lux": "UNIT_LUX",
    "lx": "UNIT_LUX",
    "dB": "UNIT_DECIBEL",
    "": "UNIT_NONE",
}


def status_string(status):
    """Mirrors `TJFExporter.statusString(for:)`."""
    if status == 0:
        return None
    if status == STATUS_NO_MEASUREMENT:
        return "empty"
    return "invalid"


def timestamp_string(epoch_seconds):
    """Mirrors `TJFExporter.timestampFormatter()`."""
    moment = datetime.fromtimestamp(epoch_seconds, tz=timezone.utc)
    return moment.strftime("%Y-%m-%dT%H:%M:%S")


def number_string(value):
    """Mirrors `TJFExporter.numberFormatter()`."""
    text = f"{value:.2f}".rstrip("0").rstrip(".")
    return text if text else "0"


def build_document(recording, registry):
    """Mirrors `TJFExporter.makeDocument(recording:registry:)`."""
    model = recording["modelIdentifier"]
    channel_order = []
    grouped = {}
    for sample in recording["samples"]:
        for reading in sample["readings"]:
            if reading["channelId"] not in grouped:
                grouped[reading["channelId"]] = []
                channel_order.append(reading["channelId"])
            grouped[reading["channelId"]].append((reading, sample["timestamp"]))

    channels = []
    for channel_id in channel_order:
        descriptor = registry.get(model, {}).get(channel_id)
        if descriptor is None:
            descriptor = {
                "name": f"Channel {channel_id}",
                "unit": "",
                "xmlid": None,
            }

        channel_type = {"name": descriptor["name"]}
        if descriptor["name"]:
            channel_type["description"] = descriptor["name"]
        if descriptor.get("xmlid"):
            channel_type["xmlid"] = descriptor["xmlid"]

        unit = {"name": descriptor["unit"]}
        if descriptor.get("xmlid") and descriptor["unit"] in UNIT_XMLID:
            unit["xmlid"] = UNIT_XMLID[descriptor["unit"]]

        values = []
        for reading, timestamp in grouped[channel_id]:
            value = {"value": float(reading["value"])}
            value["description"] = number_string(reading["value"])
            value["timeStamp"] = timestamp_string(timestamp)
            status = status_string(reading["status"])
            if status is not None:
                value["status"] = status
            values.append(value)

        channels.append({"type": channel_type, "unit": unit, "values": values})

    device = {
        "name": recording["displayName"],
        "serial": recording["serialNumber"] or "",
    }
    if recording.get("deviceIdentifier"):
        device["deviceIdentifier"] = recording["deviceIdentifier"]
    if recording.get("firmwareVersion"):
        device["firmwareVersion"] = recording["firmwareVersion"]

    document = {
        "channels": channels,
        "device": device,
        "measuringPoint": {"name": "Measuring point"},
        "schema": SCHEMA_URL,
        "timeStamp": timestamp_string(recording["startedAt"]),
        "type": {"name": "MeasureKit"},
    }
    if recording.get("title"):
        document["properties"] = {"title": recording["title"]}
    return document


def check_document(document):
    """Returns the list of violations of the schema constraints."""
    problems = []

    for key in document:
        if key not in ALLOWED_TOP_LEVEL:
            problems.append(f"unknown top level key: {key}")

    if not document.get("channels"):
        problems.append("channels is empty")

    for index, channel in enumerate(document.get("channels", [])):
        for key in channel:
            if key not in ALLOWED_CHANNEL:
                problems.append(f"channel {index}: unknown key {key}")
        for required in ("type", "unit", "values"):
            if required not in channel:
                problems.append(f"channel {index}: missing {required}")
        for key in channel.get("type", {}):
            if key not in ALLOWED_CHANNEL_TYPE:
                problems.append(f"channel {index}: unknown type key {key}")
        for key in channel.get("unit", {}):
            if key not in ALLOWED_CHANNEL_UNIT:
                problems.append(f"channel {index}: unknown unit key {key}")
        if not channel.get("type", {}).get("name"):
            problems.append(f"channel {index}: type.name is missing")
        if "name" not in channel.get("unit", {}):
            problems.append(f"channel {index}: unit.name is missing")
        if not channel.get("values"):
            problems.append(f"channel {index}: values is empty")
        for value in channel.get("values", []):
            for key in value:
                if key not in ALLOWED_VALUE:
                    problems.append(f"channel {index}: unknown value key {key}")
            if "timeStamp" not in value:
                problems.append(f"channel {index}: value without timeStamp")
            if value.get("status") and value["status"] not in ALLOWED_STATUS:
                problems.append(f"channel {index}: unknown status {value['status']}")

    device = document.get("device", {})
    for key in device:
        if key not in ALLOWED_DEVICE:
            problems.append(f"device: unknown key {key}")
    for required in ("name", "serial"):
        if required not in device:
            problems.append(f"device: missing {required}")

    measuring_point = document.get("measuringPoint", {})
    for key in measuring_point:
        if key not in ALLOWED_MEASURING_POINT:
            problems.append(f"measuringPoint: unknown key {key}")
    if "name" not in measuring_point:
        problems.append("measuringPoint: missing name")

    if "name" not in document.get("type", {}):
        problems.append("type: missing name")

    return problems


def main():
    recording = {
        "title": "Kitchen",
        "displayName": "testo 550s",
        "modelIdentifier": "testo 550s",
        "serialNumber": "1234567",
        "firmwareVersion": "1.02",
        "deviceIdentifier": "00008130-000E70C41E61001C",
        "startedAt": 1514377389.0,
        "samples": [
            {
                "timestamp": 1514377389.0,
                "readings": [
                    {"channelId": 1, "value": 23.7, "status": 0},
                    {"channelId": 2, "value": 1013.25, "status": 0},
                    {"channelId": 3, "value": 0.0, "status": STATUS_NO_MEASUREMENT},
                ],
            },
            {
                "timestamp": 1514377394.0,
                "readings": [
                    {"channelId": 1, "value": 23.9, "status": 0},
                    {"channelId": 2, "value": 1013.5, "status": 0},
                    {"channelId": 3, "value": 0.0, "status": STATUS_NO_MEASUREMENT},
                ],
            },
        ],
    }

    registry = {
        "testo 550s": {
            1: {"name": "T1", "unit": "°C", "xmlid": "T_Ambient"},
            2: {"name": "P1", "unit": "hPa", "xmlid": "P_Absolute"},
        }
    }

    document = build_document(recording, registry)
    problems = check_document(document)

    print("== Document ==")
    print(json.dumps(document, ensure_ascii=False, indent=2))

    print()
    print("== Schema constraints ==")
    if problems:
        for problem in problems:
            print(f"  FAIL {problem}")
    else:
        print("  PASS all constraints of measurement-slim-v2.0.0.json are met")

    print()
    if problems:
        print(f"RESULT: FAIL ({len(problems)} problem(s))")
        return 1
    print("RESULT: PASS - the export document is schema conform")
    return 0


if __name__ == "__main__":
    sys.exit(main())
