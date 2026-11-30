module mcp

fn test_tools_list_not_empty() {
	assert tools_list().len > 0
}

fn test_handle_rejects_non_mcp() {
	assert !handle()
}
