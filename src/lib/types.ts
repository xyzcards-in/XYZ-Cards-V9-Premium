export type OrderStatus = 'pending' | 'accepted' | 'preparing' | 'ready' | 'completed' | 'rejected';
export type Profile = { id: string; full_name: string; role: 'super_admin'|'restaurant_admin'; status: 'pending'|'approved'|'rejected'; restaurant_id: string|null; email?: string };
export type Restaurant = { id: string; name: string; slug: string; status: 'active'|'suspended'; phone?: string; address?: string };
export type MenuItem = { id: string; name: string; description: string; price: number; category: string; available: boolean; is_hidden?: boolean; image_url?: string };
export type Order = { id: string; order_number: string; customer_name: string; table_number: string; total: number; status: OrderStatus; payment_method?: 'pay_at_counter'; created_at: string; items?: Array<{ item_name: string; quantity: number; unit_price: number; line_total: number }> };
export type WaiterCall = { id: string; restaurant_id: string; table_number: string; status: 'pending'|'acknowledged'|'resolved'; created_at: string; resolved_at?: string|null };
