use crate::{RadioOptionNode, SelectOptionNode};

#[cfg(feature = "components")]
pub(crate) fn radio_options_to_owner(
    options: Vec<RadioOptionNode>,
) -> Vec<hob_components::OptionNode> {
    options
        .into_iter()
        .map(|option| hob_components::OptionNode {
            label: option.label,
            value: option.value,
            disabled: option.disabled,
        })
        .collect()
}

#[cfg(feature = "components")]
pub(crate) fn select_options_to_owner(
    options: Vec<SelectOptionNode>,
) -> Vec<hob_components::OptionNode> {
    options
        .into_iter()
        .map(|option| hob_components::OptionNode {
            label: option.label,
            value: option.value,
            disabled: false,
        })
        .collect()
}
