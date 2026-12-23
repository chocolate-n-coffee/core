package cnc_core

import editing "../domain/text_editing"

Text_Edit_Mode :: editing.Text_Edit_Mode
Text_Edit_Action :: editing.Text_Edit_Action
Text_Selection :: editing.Text_Selection
Text_Composition :: editing.Text_Composition
Text_Edit :: editing.Text_Edit
text_edit_init :: editing.text_edit_init
text_edit_destroy :: editing.text_edit_destroy
text_edit_text :: editing.text_edit_text
text_edit_selection :: editing.text_edit_selection
text_edit_selected_text :: editing.text_edit_selected_text
text_edit_set_selection :: editing.text_edit_set_selection
text_edit_apply :: editing.text_edit_apply
text_edit_insert :: editing.text_edit_insert
text_edit_composition :: editing.text_edit_composition
text_edit_set_composition :: editing.text_edit_set_composition
text_edit_clear_composition :: editing.text_edit_clear_composition
Document :: editing.Document
document_init :: editing.document_init
document_destroy :: editing.document_destroy
document_range :: editing.document_range
document_replace :: editing.document_replace
document_undo :: editing.document_undo
document_redo :: editing.document_redo
