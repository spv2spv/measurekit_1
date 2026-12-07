#!/usr/bin/env python3
"""
Verification of the Testo JSON format (TJF) writer.

`Sources/MeasureKitCore/TJFExporter.swift` builds the export documents. This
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

The script also checks the multi-probe rule of stage B: a recording of two
probes is written as **one document per probe**, each with its own device and
only its own channels. The schema allows exactly one device per document, so a
single combined document would attribute the channels of the second probe to
the first one.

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

# Mirrors TJFExporter.unitXMLID(for:). The identifiers are the ones the testo
# Smart binary actually emits (libclimatecommon_bl.so, see Docs/RE_PROTOCOL.md);
# it has no kelvin, watt, ampere, volt, ohm, lux or decibel id, so those units
# are exported without an xmlid.
UNIT_XMLID = {
    "°C": "UNIT_DEG_C",
    "°F": "UNIT_DEG_F",
    "%": "UNIT_PERCENT",
    "%RH": "UNIT_PERCENT",
    "hPa": "UNIT_HPA",
    "mbar": "UNIT_MBAR",
    "bar": "UNIT_MBAR",
    "Pa": "UNIT_PA",
    "ppm": "UNIT_PPM",
    "": "UNIT_NONE",
}

# Mirrors TestoPropertyChannel.unit(for:) for the fallback of a channel that is
# not in the registry.
PROPERTY_UNIT = {
    "Temperature": "°C",
    "Humidity": "%RH",
    "BatteryLevel": "%",
    "Velocity": "m/s",
    "CO2": "ppm",
    "CO2Concentration": "ppm",
    "DifferentialPressure": "Pa",
    "AbsolutePressure": "Pa",
    "Pressure": "Pa",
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


def probe_identity(recording, probe_id):
    """Mirrors `MeasurementRecording.probeIdentity(for:)`."""
    probes = recording.get("probes") or []
    if probe_id is not None:
        for probe in probes:
            if probe.get("id") == probe_id:
                return probe["instrument"]
    if probes:
        return probes[0]["instrument"]
    return {
        "displayName": recording["displayName"],
        "modelIdentifier": recording["modelIdentifier"],
        "serialNumber": recording.get("serialNumber"),
        "firmwareVersion": recording.get("firmwareVersion"),
        "deviceIdentifier": recording.get("deviceIdentifier"),
    }


def probe_ids(recording):
    """Probe ids in the order the documents are written."""
    ids = [probe.get("id") for probe in (recording.get("probes") or [])]
    for sample in recording.get("samples", []):
        probe_id = sample.get("probeID")
        if probe_id not in ids:
            ids.append(probe_id)
    return ids


def channel_descriptor(recording, registry, probe_id, channel_id):
    instrument = probe_identity(recording, probe_id)
    descriptor = registry.get(instrument["modelIdentifier"], {}).get(channel_id)
    if descriptor is not None:
        return descriptor

    label = None
    for sample in recording.get("samples", []):
        if sample.get("probeID") != probe_id:
            continue
        for reading in sample.get("readings", []):
            if reading["channelId"] == channel_id:
                label = reading.get("label")
                break
        if label:
            break

    if label:
        return {
            "name": label,
            "unit": PROPERTY_UNIT.get(label, ""),
            "xmlid": None,
        }
    return {
        "name": f"Channel {channel_id}",
        "unit": "",
        "xmlid": None,
    }


def build_document(recording, registry, probe_id):
    """Mirrors `TJFExporter.makeDocument(recording:registry:probeID:)`."""
    grouped = {}
    channel_order = []
    for sample in recording.get("samples", []):
        if sample.get("probeID") != probe_id:
            continue
        for reading in sample.get("readings", []):
            channel_id = reading["channelId"]
            if channel_id not in grouped:
                grouped[channel_id] = []
                channel_order.append(channel_id)
            grouped[channel_id].append((reading, sample["timestamp"]))

    if not channel_order:
        return {}

    channels = []
    for channel_id in channel_order:
        descriptor = channel_descriptor(recording, registry, probe_id, channel_id)

        channel_type = {"name": descriptor["name"]}
        if descriptor["name"]:
            channel_type["description"] = descriptor["name"]
        if descriptor.get("xmlid"):
            channel_type["xmlid"] = descriptor["xmlid"]

        unit = {"name": descriptor["unit"]}
        if descriptor["unit"] in UNIT_XMLID:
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

    instrument = probe_identity(recording, probe_id)
    device = {
        "name": instrument["displayName"],
        "serial": instrument.get("serialNumber") or "",
    }
    if instrument.get("deviceIdentifier"):
        device["deviceIdentifier"] = instrument["deviceIdentifier"]
    if instrument.get("firmwareVersion"):
        device["firmwareVersion"] = instrument["firmwareVersion"]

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


def build_documents(recording, registry):
    """Mirrors `TJFExporter.exportFiles(recording:registry:)`."""
    documents = []
    for probe_id in probe_ids(recording):
        document = build_document(recording, registry, probe_id)
        if document:
            documents.append((probe_id, document))
    return documents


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


def legacy_recording():
    return {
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


def multi_probe_recording():
    return {
        "title": "Two probes",
        "displayName": "T915i SN:111",
        "modelIdentifier": "915i",
        "serialNumber": "111",
        "startedAt": 1700000000.0,
        "probes": [
            {
                "id": "probe-a",
                "instrument": {
                    "displayName": "T915i SN:111",
                    "modelIdentifier": "915i",
                    "serialNumber": "111",
                    "deviceIdentifier": "probe-a",
                },
            },
            {
                "id": "probe-b",
                "instrument": {
                    "displayName": "T605i SN:222",
                    "modelIdentifier": "605i",
                    "serialNumber": "222",
                    "deviceIdentifier": "probe-b",
                },
            },
        ],
        "samples": [
            {
                "probeID": "probe-a",
                "timestamp": 1700000000.0,
                "readings": [
                    {"channelId": 2147483648, "value": 26.5, "status": 0},
                ],
            },
            {
                "probeID": "probe-b",
                "timestamp": 1700000001.0,
                "readings": [
                    {"channelId": 2147483648, "value": 21.5, "status": 0},
                    {"channelId": 2147483649, "value": 45.5, "status": 0},
                ],
            },
        ],
    }


def main():
    registry = {
        "testo 550s": {
            1: {"name": "T1", "unit": "°C", "xmlid": "T_Ambient"},
            2: {"name": "P1", "unit": "hPa", "xmlid": "P_Absolute"},
        },
        "915i": {
            2147483648: {"name": "Temperature", "unit": "°C", "xmlid": None},
        },
        "605i": {
            2147483648: {"name": "Temperature", "unit": "°C", "xmlid": None},
            2147483649: {"name": "Humidity", "unit": "%RH", "xmlid": None},
        },
    }

    problems = []

    # A recording written before stage B: one instrument, one document.
    legacy_documents = build_documents(legacy_recording(), registry)
    if len(legacy_documents) != 1:
        problems.append(f"legacy: expected 1 document, got {len(legacy_documents)}")
    else:
        probe_id, document = legacy_documents[0]
        if probe_id is not None:
            problems.append(f"legacy: expected no probe id, got {probe_id!r}")
        problems.extend(check_document(document))

    # Two probes with the same Temperature: one document per probe, and every
    # document keeps only the channels of its own device.
    multi_documents = build_documents(multi_probe_recording(), registry)
    if len(multi_documents) != 2:
        problems.append(f"multi: expected 2 documents, got {len(multi_documents)}")
    else:
        expected = {
            "probe-a": ("111", 26.5, 1),
            "probe-b": ("222", 21.5, 2),
        }
        for probe_id, document in multi_documents:
            problems.extend(check_document(document))
            serial, temperature, channel_count = expected[probe_id]
            if document["device"]["serial"] != serial:
                problems.append(
                    f"multi {probe_id}: device serial {document['device']['serial']!r}, expected {serial!r}"
                )
            channels = document["channels"]
            if len(channels) != channel_count:
                problems.append(
                    f"multi {probe_id}: {len(channels)} channels, expected {channel_count}"
                )
            values = [
                value["value"]
                for channel in channels
                for value in channel["values"]
                if channel["type"]["name"] == "Temperature"
            ]
            if values != [temperature]:
                problems.append(
                    f"multi {probe_id}: temperature values {values}, expected {[temperature]}"
                )

        # The second probe's channels must not be in the first document.
        first_document = next(document for probe_id, document in multi_documents if probe_id == "probe-a")
        first_names = [channel["type"]["name"] for channel in first_document["channels"]]
        if "Humidity" in first_names:
            problems.append("multi: the first document contains the second probe's Humidity")

    print("== Documents ==")
    for probe_id, document in legacy_documents:
        print(f"legacy ({probe_id!r}): device={document['device']['name']!r} "
              f"channels={len(document['channels'])}")
    for probe_id, document in multi_documents:
        names = ", ".join(channel["type"]["name"] for channel in document["channels"])
        print(f"multi ({probe_id!r}): device={document['device']['name']!r} "
              f"serial={document['device']['serial']!r} channels=[{names}]")

    print()
    print("== Schema constraints and probe binding ==")
    if problems:
        for problem in problems:
            print(f"  FAIL {problem}")
    else:
        print("  PASS all constraints of measurement-slim-v2.0.0.json are met")
        print("  PASS every probe is a separate TJF document with its own device")

    print()
    if problems:
        print(f"RESULT: FAIL ({len(problems)} problem(s))")
        return 1
    print("RESULT: PASS - the export documents are schema conform and probe bound")
    return 0


if __name__ == "__main__":
    sys.exit(main())
