module main

fn test_sync_provider_catalog() {
	assert sync_provider_id(SyncProvider.google_drive) == 'google_drive'
	assert sync_provider_transport(SyncProvider.google_drive) == SyncTransport.oauth_api
	assert (sync_provider_from_id('google_drive') or { panic('missing provider') }) == SyncProvider.google_drive
	assert sync_provider_id(SyncProvider.one_drive) == 'one_drive'
	assert sync_provider_transport(SyncProvider.one_drive) == SyncTransport.oauth_api
	assert (sync_provider_from_id('one_drive') or { panic('missing provider') }) == SyncProvider.one_drive
	assert sync_provider_id(SyncProvider.icloud_drive) == 'icloud_drive'
	assert sync_provider_transport(SyncProvider.icloud_drive) == SyncTransport.mounted_folder
	assert (sync_provider_from_id('icloud_drive') or { panic('missing provider') }) == SyncProvider.icloud_drive
	assert sync_provider_id(SyncProvider.dropbox) == 'dropbox'
	assert sync_provider_transport(SyncProvider.dropbox) == SyncTransport.oauth_api
	assert (sync_provider_from_id('dropbox') or { panic('missing provider') }) == SyncProvider.dropbox
	assert sync_provider_id(SyncProvider.sftp) == 'sftp'
	assert sync_provider_transport(SyncProvider.sftp) == SyncTransport.sftp
	assert (sync_provider_from_id('sftp') or { panic('missing provider') }) == SyncProvider.sftp
	assert sync_provider_id(SyncProvider.ftps) == 'ftps'
	assert sync_provider_transport(SyncProvider.ftps) == SyncTransport.ftps
	assert (sync_provider_from_id('ftps') or { panic('missing provider') }) == SyncProvider.ftps
	assert sync_provider_id(SyncProvider.ftp) == 'ftp'
	assert sync_provider_transport(SyncProvider.ftp) == SyncTransport.legacy_ftp
	assert (sync_provider_from_id('ftp') or { panic('missing provider') }) == SyncProvider.ftp
	assert sync_provider_id(SyncProvider.smb) == 'smb'
	assert sync_provider_transport(SyncProvider.smb) == SyncTransport.mounted_folder
	assert (sync_provider_from_id('smb') or { panic('missing provider') }) == SyncProvider.smb
	assert sync_provider_id(SyncProvider.nfs) == 'nfs'
	assert sync_provider_transport(SyncProvider.nfs) == SyncTransport.mounted_folder
	assert (sync_provider_from_id('nfs') or { panic('missing provider') }) == SyncProvider.nfs
	assert sync_provider_id(SyncProvider.webdav) == 'webdav'
	assert sync_provider_transport(SyncProvider.webdav) == SyncTransport.webdav
	assert (sync_provider_from_id('webdav') or { panic('missing provider') }) == SyncProvider.webdav
	assert sync_provider_id(SyncProvider.local_folder) == 'local_folder'
	assert sync_provider_transport(SyncProvider.local_folder) == SyncTransport.mounted_folder
	assert (sync_provider_from_id('local_folder') or { panic('missing provider') }) == SyncProvider.local_folder
	if unexpected := sync_provider_from_id('unknown') {
		panic(sync_provider_id(unexpected))
	}
}
