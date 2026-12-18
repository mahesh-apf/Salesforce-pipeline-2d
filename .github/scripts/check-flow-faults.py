#!/usr/bin/env python3
"""Fails if a changed Flow has an element that can fail but has no fault path.

Usage: check-flow-faults.py <flow.flow-meta.xml>...
Static: parses the XML only. Elements checked are the ones the Flow Builder lets you
give a fault path: Get/Create/Update/Delete Records, Actions and Apex plug-ins.
Before-save record-triggered flows are skipped (they cannot have fault paths).
"""
import sys
import xml.etree.ElementTree as ET

NS = "{http://soap.sforce.com/2006/04/metadata}"
CHECKED = ("recordLookups", "recordCreates", "recordUpdates", "recordDeletes",
           "actionCalls", "apexPluginCalls")

def text(node, tag):
    child = node.find(NS + tag)
    return child.text.strip() if child is not None and child.text else ""

bad = 0
for path in sys.argv[1:]:
    root = ET.parse(path).getroot()
    start = root.find(NS + "start")
    if start is not None and text(start, "triggerType") == "RecordBeforeSave":
        print(f"SKIP    {path}: before-save flow, fault paths are not available")
        continue
    flow = path.rsplit("/", 1)[-1].removesuffix(".flow-meta.xml")
    found = 0
    for kind in CHECKED:
        for el in root.findall(NS + kind):
            if el.find(NS + "faultConnector") is None:
                name = text(el, "name") or "?"
                print(f"::error title=Flow without fault path::{flow}: {kind} element '{name}' has no fault path")
                found += 1
    bad += found
    if not found:
        print(f"OK      {flow}: every element that can fail has a fault path")
sys.exit(1 if bad else 0)
