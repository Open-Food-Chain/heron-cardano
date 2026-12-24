"""Turns a transaction's stored metadata into what goes on the blockchain."""
import json
from typing import Any

from pycardano import AlonzoMetadata, AuxiliaryData, Metadata


class InvalidMetadataError(ValueError):
    """The metadata cannot be written to Cardano. Retrying does not help."""


def build_auxiliary_data(metadata: Any) -> AuxiliaryData:
    """
    Builds the auxiliary data, or raises InvalidMetadataError. Cardano allows
    at most 64 bytes per text value; longer text must be sent as a list of
    shorter pieces. The API calls this to refuse bad metadata, and the worker
    calls it so a transaction is never sent without its metadata.
    """
    try:
        if isinstance(metadata, str):
            metadata = json.loads(metadata)
        labels = {int(k): v for k, v in metadata.items()}
        data = AuxiliaryData(AlonzoMetadata(metadata=Metadata(labels)))
        data.to_cbor()
        return data
    except Exception as e:
        raise InvalidMetadataError(f"Invalid metadata: {e}") from e
