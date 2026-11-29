@extends('layouts.app')

@section('title', 'Users')

@include('partials._admin-refresh')

@section('content')
<div class="admin-refresh admin-refresh-queue">
<div class="page-head">

    <div>
        <h1 class="page-title">Users</h1>
        <div class="page-desc">Manage all registered users</div>
    </div>

    <div class="page-actions">
        <a href="{{ route('users.create') }}" class="btn btn-farm">
            <i class="bi bi-person-plus me-1"></i> Add User
        </a>
    </div>

</div>

@if(session('success'))
    <div class="alert alert-success alert-dismissible fade show" role="alert">
        {{ session('success') }}
        <button type="button" class="btn-close" data-bs-dismiss="alert"></button>
    </div>
@endif

<div class="stat-grid">

    <div class="stat-card">
        <div class="stat-icon tint-green">
            <i class="bi bi-people"></i>
        </div>
        <div>
            <div class="stat-value">{{ $counts['total'] }}</div>
            <div class="stat-label">Total registered users</div>
        </div>
    </div>

    <div class="stat-card">
        <div class="stat-icon tint-amber">
            <i class="bi bi-person-check"></i>
        </div>
        <div>
            <div class="stat-value">{{ $counts['active'] }}</div>
            <div class="stat-label">Active users</div>
        </div>
    </div>

    <div class="stat-card">
        <div class="stat-icon tint-slate">
            <i class="bi bi-shop"></i>
        </div>
        <div>
            <div class="stat-value">{{ $counts['farmers'] }}</div>
            <div class="stat-label">Farmers</div>
        </div>
    </div>

    <div class="stat-card">
        <div class="stat-icon tint-red">
            <i class="bi bi-person-x"></i>
        </div>
        <div>
            <div class="stat-value">{{ $counts['deactivated'] }}</div>
            <div class="stat-label">Deactivated</div>
        </div>
    </div>

</div>

<div class="panel">

    <!-- Search & Filters -->
    <form method="GET" action="{{ route('users') }}" class="filter-bar">

        <div class="filter-grow">
            <div class="input-group">
                <span class="input-group-text">
                    <i class="bi bi-search"></i>
                </span>
                <input
                    type="text"
                    name="search"
                    value="{{ request('search') }}"
                    class="form-control"
                    placeholder="Search by name, email, mobile or ID">
                <button class="btn btn-farm" type="submit">
                    Search
                </button>
            </div>
        </div>

        <div class="filter-auto">
            <select name="role" class="form-select" data-submit-on-change="submit">
                <option value="">All Roles</option>
                <option value="FARMER" {{ request('role') == 'FARMER' ? 'selected' : '' }}>Farmer</option>
                <option value="BUYER" {{ request('role') == 'BUYER' ? 'selected' : '' }}>Buyer</option>
                <option value="ADMIN" {{ request('role') == 'ADMIN' ? 'selected' : '' }}>Admin</option>
            </select>
        </div>

        <div class="filter-auto">
            <select name="status" class="form-select" data-submit-on-change="submit">
                <option value="">All Status</option>
                <option value="ACTIVE" {{ request('status') == 'ACTIVE' ? 'selected' : '' }}>Active</option>
                <option value="PENDING_VERIFICATION" {{ request('status') == 'PENDING_VERIFICATION' ? 'selected' : '' }}>Pending Verification</option>
                <option value="DEACTIVATED" {{ request('status') == 'DEACTIVATED' ? 'selected' : '' }}>Deactivated</option>
            </select>
        </div>

        <div class="filter-auto">
            <select name="membership" class="form-select" aria-label="Filter by membership" data-submit-on-change="submit">
                <option value="">All Memberships</option>
                <option value="premium" {{ request('membership') == 'premium' ? 'selected' : '' }}>Premium</option>
                <option value="standard" {{ request('membership') == 'standard' ? 'selected' : '' }}>Standard</option>
            </select>
        </div>

    </form>

    <div class="table-responsive">
        <table class="data-table">

            <thead>
                <tr>
                    <th>ID</th>
                    <th>Name</th>
                    <th>Email</th>
                    <th>Role</th>
                    <th>Status</th>
                    <th>Actions</th>
                </tr>
            </thead>

            <tbody>

            @forelse($users as $user)

                <tr>
                    <td><span class="id-cell">{{ $user->USR_ID }}</span></td>
                    <td>{{ $user->USR_NAME }} @include('users.partials.premium-indicator')</td>
                    <td class="cell-secondary">{{ $user->USR_EMAIL }}</td>
                    <td>
                        @if($user->USR_ROLE == 'ADMIN')
                            <span class="badge badge-soft-danger">Admin</span>
                        @elseif($user->isFarmer())
                            <span class="badge badge-soft-success">Farmer</span>
                        @else
                            <span class="badge badge-soft-neutral">Buyer</span>
                        @endif
                    </td>
                    <td>
                        @if($user->USR_STATUS == 'ACTIVE')
                            <span class="badge badge-soft-success">Active</span>
                        @elseif($user->USR_STATUS == 'PENDING_VERIFICATION')
                            <span class="badge badge-soft-warning">Pending Verification</span>
                        @else
                            <span class="badge badge-soft-neutral">Deactivated</span>
                        @endif
                    </td>
                    <td>
                        <div class="actions">
                            <a href="{{ route('users.show', $user->USR_ID) }}"
                               class="btn-icon" title="View">
                                <i class="bi bi-eye"></i>
                            </a>

                            <a href="{{ route('users.edit', $user->USR_ID) }}"
                               class="btn-icon" title="Edit">
                                <i class="bi bi-pencil"></i>
                            </a>

                            <form method="POST" action="{{ route('users.destroy', $user->USR_ID) }}"
                                  class="d-inline"
                                  data-confirm-title="Suspend user?"
                                  data-confirm-text="{{ $user->USR_NAME }} will be signed out and has 72 hours to appeal from the sign-in screen. Their farms and listings stay hidden while the account is suspended."
                                  data-confirm-input="USR_TAKEDOWN_REASON"
                                  data-confirm-input-label="Reason for deactivation"
                                  data-confirm-tone="danger">
                                @csrf
                                @method('DELETE')
                                <button type="submit" class="btn-icon danger" title="Deactivate">
                                    <i class="bi bi-trash"></i>
                                </button>
                            </form>
                        </div>
                    </td>
                </tr>

            @empty

                <tr>
                    <td colspan="6">
                        <div class="empty-state">
                            <i class="bi bi-people empty-icon"></i>
                            <p>No users found.</p>
                        </div>
                    </td>
                </tr>

            @endforelse

            </tbody>

        </table>
    </div>

    <div class="panel-body pt-0 pb-3">
        {{ $users->links() }}
    </div>

</div>
</div>
@endsection
