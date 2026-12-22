module syncnative

fn test_native_invalid_request() {
	response := sync_mounted('not-json') or { panic(err) }
	assert response.contains('"ok":false')
	assert response.contains('invalid_request')
}
