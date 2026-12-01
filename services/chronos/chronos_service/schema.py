from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, StrictInt, model_validator

from .config import MAX_BATCH, MAX_CONTEXT, MAX_HORIZON, MAX_VALUE, MIN_CONTEXT

Value = Annotated[float, Field(strict=True, allow_inf_nan=False, ge=-MAX_VALUE, le=MAX_VALUE)]
SeriesId = Annotated[str, Field(strict=True, min_length=1, max_length=80, pattern=r"^[A-Za-z0-9_.:-]+$")]


class SeriesInput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: SeriesId
    values: Annotated[list[Value], Field(min_length=MIN_CONTEXT, max_length=MAX_CONTEXT)]


class ForecastRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    series: Annotated[list[SeriesInput], Field(min_length=1, max_length=MAX_BATCH)]
    horizon: Annotated[StrictInt, Field(ge=1, le=MAX_HORIZON)]

    @model_validator(mode="after")
    def unique_ids(self):
        ids = [item.id for item in self.series]
        if len(ids) != len(set(ids)):
            raise ValueError("Series IDs must be unique within a request.")
        return self
