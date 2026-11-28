"""Balance the complete Xcode test inventory across five simulator runners."""

import hashlib
import json
import sys


SUITE_SECONDS = {
    "MapInteractionTests": 30,
    "SheetStateVisualTests": 55,
    "SheetGestureOwnershipTests": 37,
    "SheetGestureTests": 60,
    "SettingsDismissalTests": 51,
    "StartupTests": 51,
    "RoutePickerTransitionTests": 86,
}

# Seed with individual durations retained in private November 28 diagnostics.
# Failed cases can be slower or faster than passes, so these are planning weights.
CASE_SECONDS = {
    "cf3661cd06a00d07": 142,
    "e382fec75cacc341": 27,
    "b216d7d82712f3bf": 47,
    "52fd01d90498a758": 50,
    "8c13d396d8870114": 113,
    "3e97846507d7fe69": 41,
    "d8648fc4dfc4a7bc": 51,
    "4cf3390c4a6a1791": 57,
    "f6e2e2d70312d89d": 30,
    "851f99fd17925a5e": 45,
    "5d1a0398c87fe6fd": 112,
    "18291da1b55feac4": 34,
}


def plan(inventory, count):
    if inventory["errors"]:
        raise ValueError("Xcode did not produce a complete test inventory")
    identifiers = sorted({
        test["identifier"]
        for value in inventory["values"]
        for test in value["enabledTests"]
    })
    if len(identifiers) < count:
        raise ValueError("The Xcode test inventory cannot fill every shard")

    weights = {}
    for identifier in identifiers:
        _, suite, case = identifier.split("/", 2)
        key = hashlib.sha256(f"{suite}/{case.removesuffix('()')}".encode()).hexdigest()[:16]
        weights[identifier] = CASE_SECONDS.get(key, SUITE_SECONDS.get(suite, 60))
    shards = [[] for _ in range(count)]
    totals = [0] * count
    for identifier in sorted(identifiers, key=lambda name: (-weights[name], name)):
        index = min(range(count), key=lambda i: (totals[i], i))
        shards[index].append(identifier)
        totals[index] += weights[identifier]
    return shards, totals


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as stream:
        shards, totals = plan(json.load(stream), 5)
    index = int(sys.argv[2])
    # Test identifiers stay in files on the runner, never in public logs.
    print("\n".join(f"-only-testing:{name}" for name in sorted(shards[index])))
    print(f"Shard {index + 1}: {len(shards[index])} tests, {totals[index]} estimated seconds.", file=sys.stderr)
