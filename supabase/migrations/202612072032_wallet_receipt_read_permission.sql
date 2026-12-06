-- Finance readers may inspect receipt evidence; only finance.refund can approve or edit receiving accounts.
alter policy "read own or finance wallet receipts" on storage.objects
  using (bucket_id='festival-wallet-receipts' and ((storage.foldername(name))[1]=auth.uid()::text or private.has_permission('finance.read') or private.has_permission('finance.refund')));
