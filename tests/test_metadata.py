"""Run with: pytest tests/test_metadata.py (no network or database needed)."""
import pytest

from heron_app.utils.metadata import InvalidMetadataError, build_auxiliary_data


def record(value):
    return {"674": {"msg": [{"file": value}]}}


@pytest.mark.parametrize("value", ["", "x" * 64, ["x" * 64, "y" * 10], "\u00e9" * 32])
def test_accepts_text_within_the_limit(value):
    data = build_auxiliary_data(record(value))
    assert data.data.metadata[674]["msg"][0]["file"] == value


@pytest.mark.parametrize("value", ["x" * 65, "\u00e9" * 33, ["x" * 65], None])
def test_refuses_what_cardano_cannot_store(value):
    with pytest.raises(InvalidMetadataError):
        build_auxiliary_data(record(value))


def test_reads_metadata_stored_as_a_json_string():
    assert build_auxiliary_data('{"674": {"msg": ["ok"]}}').data.metadata[674]["msg"] == ["ok"]


@pytest.mark.parametrize("value", ["not json", {"abc": "x"}, [1]])
def test_refuses_malformed_metadata(value):
    with pytest.raises(InvalidMetadataError):
        build_auxiliary_data(value)
