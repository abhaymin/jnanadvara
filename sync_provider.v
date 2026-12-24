module main

// Shared wire identifiers. This catalog does not imply an adapter is connected.
enum SyncProvider {
	google_drive
	one_drive
	icloud_drive
	dropbox
	sftp
	ftps
	ftp
	smb
	nfs
	webdav
	local_folder
}

enum SyncTransport {
	oauth_api
	mounted_folder
	sftp
	ftps
	legacy_ftp
	webdav
}

fn sync_provider_id(provider SyncProvider) string {
	return match provider {
		.google_drive { 'google_drive' }
		.one_drive { 'one_drive' }
		.icloud_drive { 'icloud_drive' }
		.dropbox { 'dropbox' }
		.sftp { 'sftp' }
		.ftps { 'ftps' }
		.ftp { 'ftp' }
		.smb { 'smb' }
		.nfs { 'nfs' }
		.webdav { 'webdav' }
		.local_folder { 'local_folder' }
	}
}

fn sync_provider_from_id(id string) ?SyncProvider {
	match id {
		'google_drive' { return SyncProvider.google_drive }
		'one_drive' { return SyncProvider.one_drive }
		'icloud_drive' { return SyncProvider.icloud_drive }
		'dropbox' { return SyncProvider.dropbox }
		'sftp' { return SyncProvider.sftp }
		'ftps' { return SyncProvider.ftps }
		'ftp' { return SyncProvider.ftp }
		'smb' { return SyncProvider.smb }
		'nfs' { return SyncProvider.nfs }
		'webdav' { return SyncProvider.webdav }
		'local_folder' { return SyncProvider.local_folder }
		else { return none }
	}
}

fn sync_provider_transport(provider SyncProvider) SyncTransport {
	return match provider {
		.google_drive { SyncTransport.oauth_api }
		.one_drive { SyncTransport.oauth_api }
		.icloud_drive { SyncTransport.mounted_folder }
		.dropbox { SyncTransport.oauth_api }
		.sftp { SyncTransport.sftp }
		.ftps { SyncTransport.ftps }
		.ftp { SyncTransport.legacy_ftp }
		.smb { SyncTransport.mounted_folder }
		.nfs { SyncTransport.mounted_folder }
		.webdav { SyncTransport.webdav }
		.local_folder { SyncTransport.mounted_folder }
	}
}
